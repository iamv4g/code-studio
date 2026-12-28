import './browserStandIns.js';
import { ContentWidgetPositionPreference, IContentWidget, IContentWidgetRenderedCoordinate, IOverlayWidget, IOverlayWidgetPosition, OverlayWidgetPositionPreference } from '../../upstream/src/vs/editor/browser/editorBrowser.js';
import { RenderingContext } from '../../upstream/src/vs/editor/browser/view/renderingContext.js';
import { ViewContentWidgets } from '../../upstream/src/vs/editor/browser/viewParts/contentWidgets/contentWidgets.js';
import { ViewOverlayWidgets } from '../../upstream/src/vs/editor/browser/viewParts/overlayWidgets/overlayWidgets.js';
import { FastDomNode } from '../../upstream/src/vs/base/browser/fastDomNode.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { ScrollType } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { PositionAffinity } from '../../upstream/src/vs/editor/common/model.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { ViewportData } from '../../upstream/src/vs/editor/common/viewLayout/viewLinesViewportData.js';
import { ViewContext } from '../../upstream/src/vs/editor/common/viewModel/viewContext.js';
import { ViewModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelImpl.js';
import { IColorTheme } from '../../upstream/src/vs/platform/theme/common/themeService.js';
import { createConfigurations, createModel } from './cursorSetup.js';
import { Anchor, createChangingViewModel, followText, TextStep, TextSteps } from './textSteps.js';
import { Configuration } from './viewModel.js';

interface Place { line: number; column: number; other: [number, number] | null; preference: keyof typeof preferences; affinity: PositionAffinity | null }
interface Size { width: number; height: number }
type Corner = { corner: number; stackOrdinal: number | null } | { left: number; top: number };

type Change =
	| { kind: 'add'; place: Place | null; size: Size; overflows: boolean }
	| { kind: 'move'; widget: number; place: Place | null }
	| { kind: 'resize'; widget: number; size: Size }
	| { kind: 'remove' | 'addAgain'; widget: number }
	| { kind: 'addOverlay'; corner: Corner | null; size: Size; minWidth: number }
	| { kind: 'moveOverlay'; widget: number; corner: Corner | null }
	| { kind: 'widen'; widget: number; minWidth: number }
	| { kind: 'removeOverlay'; widget: number };

interface Input {
	text: string;
	tabSize: number;
	settings: Record<string, unknown>;
	cellWidth: number;
	window: Size & { left: number; top: number };
	steps: ({ kind: 'widgets'; changes: Change[] } | { kind: 'scroll'; numbers: number[] } | TextStep)[];
}

const preferences = {
	above: [ContentWidgetPositionPreference.ABOVE],
	below: [ContentWidgetPositionPreference.BELOW],
	aboveElseBelow: [ContentWidgetPositionPreference.ABOVE, ContentWidgetPositionPreference.BELOW],
	belowElseAbove: [ContentWidgetPositionPreference.BELOW, ContentWidgetPositionPreference.ABOVE],
	aboveElseExact: [ContentWidgetPositionPreference.ABOVE, ContentWidgetPositionPreference.EXACT],
	belowElseExact: [ContentWidgetPositionPreference.BELOW, ContentWidgetPositionPreference.EXACT],
	exact: [ContentWidgetPositionPreference.EXACT],
};
const sides = ['exact', 'above', 'below'];

/** As much of an element as upstream asks for. */
class Element {
	readonly style: Record<string, string> = {};
	parentElement: Element | null = null;
	/** Where it is in the window, and its size. */
	rect: Size & { left: number; top: number } = { left: 0, top: 0, width: 0, height: 0 };
	constructor(readonly ownerDocument: unknown) { }
	get clientWidth(): number { return this.rect.width; }
	get clientHeight(): number { return this.rect.height; }
	/** A page takes no width below 0, which upstream asks for if there is no room for the text at all. */
	get maxWidth(): number { return this.style.maxWidth === undefined ? Infinity : Math.max(0, parseFloat(this.style.maxWidth)); }
	getBoundingClientRect(): unknown { return { ...this.rect, width: Math.min(this.rect.width, this.maxWidth) }; }
	appendChild(): void { }
	remove(): void { }
	contains(): boolean { return false; }
	setAttribute(): void { }
	removeAttribute(): void { }
}

/** What the owner of a widget has. */
interface Content { widget: IContentWidget; element: Element; place: Place | null; anchor: Anchor | null; other: Anchor | null; isAdded: boolean; rendered: unknown }
interface Overlay { widget: IOverlayWidget; element: Element; position: IOverlayWidgetPosition | null; minWidth: number; isAdded: boolean }

export function editorWidgets(input: Input): unknown {
	const model = createModel(input.text, createConfigurations({}), { tabSize: input.tabSize });
	const { document } = globalThis;
	const page = { body: {}, activeElement: null } as Record<string, unknown>;
	const window = { scrollX: 0, scrollY: 0, innerWidth: input.window.width, innerHeight: input.window.height, document: page } as Record<string, unknown>;
	window.window = window;
	page.defaultView = window;
	(page.body as Record<string, unknown>).ownerDocument = page;
	page.createElement = () => new Element(page);
	globalThis.document = page as unknown as Document;
	const editor = new Editor(model, input, page);
	try {
		return input.steps.map(step => editor.perform(step));
	} finally {
		editor.dispose();
		model.dispose();
		globalThis.document = document;
	}
}

class Editor {
	private readonly configuration: Configuration;
	private readonly viewModel: ViewModel;
	private readonly text: TextSteps;
	private readonly root: Element;
	private readonly contents: ViewContentWidgets;
	private readonly overlays: ViewOverlayWidgets;
	private readonly content: Content[] = [];
	private readonly overlay: Overlay[] = [];

	constructor(private readonly model: TextModel, private readonly input: Input, private readonly page: unknown) {
		// In the port widgets that overflow the editor are always placed as with this option; see port/notes/view.md.
		this.configuration = new Configuration({ ...input.settings, fixedOverflowWidgets: true }, () => { });
		this.viewModel = createChangingViewModel(model, this.configuration);
		this.viewModel.viewLayout.setMaxLineWidth(200);
		this.text = new TextSteps(model, this.viewModel, this.configuration);
		this.root = new Element(page);
		const context = new ViewContext(this.configuration as unknown as IEditorConfiguration, { type: 'dark' } as unknown as IColorTheme, this.viewModel);
		const root = new FastDomNode(this.root as unknown as HTMLElement);
		this.contents = new ViewContentWidgets(context, root);
		this.overlays = new ViewOverlayWidgets(context, root);
		model.onDidChangeContent(event => {
			for (const it of this.content) {
				for (const anchor of it.isAdded && !event.isEolChange ? [it.anchor, it.other] : []) {
					if (anchor !== null) {
						followText(anchor, event, model);
						this.validate(anchor);
					}
				}
			}
		});
	}

	dispose(): void {
		this.contents.dispose();
		this.overlays.dispose();
		this.viewModel.dispose();
	}

	perform(step: Input['steps'][number]): unknown {
		if (step.kind === 'widgets') {
			step.changes.forEach(change => this.change(change));
		} else if (step.kind === 'scroll') {
			this.viewModel.viewLayout.setScrollPosition({ scrollTop: step.numbers[0], scrollLeft: step.numbers[1] }, ScrollType.Immediate);
		} else {
			this.text.run(step);
		}
		if (step.kind === 'edit' || step.kind === 'undo' || step.kind === 'value' || step.kind === 'configure') {
			// The number of its line is its owner's to correct, which the port does by itself. After another width of the editor upstream
			// keeps the size that the widget had before, until its owner asks for a new place.
			this.content.forEach(it => this.layout(it));
		}
		return this.describe();
	}

	private change(change: Change): void {
		switch (change.kind) {
			case 'add': {
				const element = new Element(this.page);
				const it = { element, isAdded: false, rendered: null } as unknown as Content;
				it.widget = {
					allowEditorOverflow: change.overflows,
					getId: () => `${this.content.indexOf(it)}`, getDomNode: () => element as unknown as HTMLElement, getPosition: () => null,
					afterRender: (side, coordinate) => { it.rendered = coordinate && this.describePlace(it, side!, coordinate); },
				};
				this.setPlace(it, change.place);
				this.setSize(element, change.size);
				this.content.push(it);
				this.add(it);
				return;
			}
			case 'addOverlay': {
				const element = new Element(this.page);
				const it = { element, isAdded: true, minWidth: change.minWidth } as Overlay;
				it.widget = {
					getId: () => `${this.overlay.indexOf(it)}`, getDomNode: () => element as unknown as HTMLElement, getPosition: () => null,
					getMinContentWidthInPx: () => it.minWidth,
				};
				this.setSize(element, change.size);
				this.overlay.push(it);
				this.overlays.addWidget(it.widget);
				this.moveOverlay(it, change.corner);
				return;
			}
			case 'moveOverlay': case 'widen': case 'removeOverlay': {
				const it = this.overlay[change.widget % this.overlay.length];
				if (!it?.isAdded) {
					return;
				}
				switch (change.kind) {
					case 'moveOverlay': return this.moveOverlay(it, change.corner);
					case 'widen':
						it.minWidth = change.minWidth;
						return void this.overlays.setWidgetPosition(it.widget, it.position);
					case 'removeOverlay':
						it.isAdded = false;
						return this.overlays.removeWidget(it.widget);
				}
			}
		}
		const it = this.content[change.widget % this.content.length];
		if (it === undefined) {
			return;
		}
		switch (change.kind) {
			case 'move':
				this.setPlace(it, change.place);
				if (it.isAdded) {
					this.validateBoth(it);
				}
				break;
			case 'resize': this.setSize(it.element, change.size); break;
			case 'remove':
				it.isAdded = false;
				it.rendered = null;
				return this.contents.removeWidget(it.widget);
			case 'addAgain':
				if (!it.isAdded) {
					this.add(it);
				}
				return;
		}
		this.layout(it);
	}

	private add(it: Content): void {
		it.isAdded = true;
		this.validateBoth(it);
		this.contents.addWidget(it.widget);
		this.layout(it);
	}

	private setPlace(it: Content, place: Place | null): void {
		it.place = place;
		it.anchor = place && { line: place.line, column: place.column, isBehindLine: false };
		it.other = place?.other ? { line: place.other[0], column: place.other[1], isBehindLine: false } : null;
	}

	/** Part of a pixel counts as a whole one in the port, so that nothing of a widget is cut off. */
	private setSize(element: Element, { width, height }: Size): void {
		element.rect = { left: 0, top: 0, width: Math.ceil(width), height: Math.ceil(height) };
	}

	private validateBoth(it: Content): void {
		[it.anchor, it.other].forEach(anchor => anchor && this.validate(anchor));
	}

	private validate(anchor: Anchor): void {
		const { lineNumber, column } = this.model.validatePosition(new Position(anchor.line, anchor.column));
		anchor.line = lineNumber;
		anchor.column = column;
	}

	private layout({ widget, place, anchor, other, isAdded }: Content): void {
		const toPosition = (anchor: Anchor | null) => anchor && new Position(anchor.line, anchor.column);
		if (isAdded) {
			this.contents.setWidgetPosition(widget, toPosition(anchor), toPosition(other), place && preferences[place.preference], place && place.affinity);
		}
	}

	private moveOverlay(it: Overlay, corner: Corner | null): void {
		it.position = corner && ('corner' in corner
			? { preference: [OverlayWidgetPositionPreference.TOP_RIGHT_CORNER, OverlayWidgetPositionPreference.BOTTOM_RIGHT_CORNER, OverlayWidgetPositionPreference.TOP_CENTER][corner.corner], stackOrdinal: corner.stackOrdinal ?? undefined }
			: { preference: corner });
		// Upstream leaves a widget in the middle that comes back from there to its corner, since it does not know that it has moved it.
		(this.overlays as any)._widgets[it.widget.getId()].domNode.setRight('');
		this.overlays.setWidgetPosition(it.widget, it.position);
	}

	private describePlace({ widget }: Content, side: ContentWidgetPositionPreference, { left, top }: IContentWidgetRenderedCoordinate): unknown {
		// Upstream counts such a place from the corner of the editor, also where all others are counted from that of the window, and forgets
		// that the text has scrolled to the side.
		const isInEditor = widget.allowEditorOverflow && side === ContentWidgetPositionPreference.EXACT;
		return [sides[side], left + (isInEditor ? this.input.window.left - this.viewModel.viewLayout.getCurrentScrollLeft() : 0), top + (isInEditor ? this.input.window.top : 0)];
	}

	private describe(): unknown {
		const { input, viewModel, configuration, root } = this;
		const { viewLayout } = viewModel;
		const layoutInfo = configuration.options.get(EditorOption.layoutInfo);
		root.rect = { left: input.window.left, top: input.window.top, width: layoutInfo.width, height: layoutInfo.height };
		const viewportData = viewLayout.getLinesViewportData();
		const { startLineNumber, endLineNumber } = viewportData;
		const context = {
			scrollTop: viewLayout.getCurrentScrollTop(), scrollLeft: viewLayout.getCurrentScrollLeft(), bigNumbersDelta: 0,
			viewportWidth: viewLayout.getCurrentViewport().width, viewportHeight: viewLayout.getCurrentViewport().height,
			getVerticalOffsetForLineNumber: (line: number) => viewLayout.getVerticalOffsetForLineNumber(line),
			getLineHeightForLineNumber: (line: number) => viewLayout.getLineHeightForLineNumber(line),
			visibleRangeForPosition: ({ lineNumber, column }: Position) => lineNumber < startLineNumber || lineNumber > endLineNumber ? null : { left: (column - 1) * input.cellWidth },
		} as unknown as RenderingContext;
		for (const part of [this.contents, this.overlays]) {
			part.onBeforeRender(viewportData as unknown as ViewportData);
			part.prepareRender(context);
			part.render(context);
		}
		const number = (value: string | undefined) => value === undefined || value === '' ? null : parseFloat(value);
		return [
			viewLayout.getScrollWidth(),
			this.content.map(it => it.isAdded ? [
				it.anchor && [it.anchor.line, it.anchor.column], it.other && [it.other.line, it.other.column],
				// It is set only while the place is in view.
				it.rendered, it.rendered && it.element.maxWidth,
			] : null),
			this.overlay.map(({ isAdded, position, element: { style, rect } }) => {
				if (!isAdded || position === null) {
					return null;
				}
				if (position.preference === OverlayWidgetPositionPreference.TOP_CENTER) {
					// Upstream puts the right edge there; see port/notes/view.md.
					return ['center', number(style.top)];
				}
				return typeof position.preference === 'object' ? [number(style.left), number(style.top)] : [layoutInfo.width - number(style.right)! - rect.width, number(style.top)];
			}),
		];
	}
}
