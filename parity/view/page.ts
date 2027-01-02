// The editor of VS Code in a page, which answers the inputs of the comparison
// of the view.
import { InMemoryClipboardMetadataManager } from '../../upstream/src/vs/editor/browser/controller/editContext/clipboardUtils.js';
import { EditorOption, EditorOptions, IRulerOption, RenderLineNumbersType } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { MouseTargetFactory, PointerHandlerLastRenderData } from '../../upstream/src/vs/editor/browser/controller/mouseTarget.js';
import { ContentWidgetPositionPreference, IContentWidget, IMouseTarget, IMouseTargetOutsideEditor, IOverlayWidget, IOverviewRuler, MouseTargetType, OverlayWidgetPositionPreference } from '../../upstream/src/vs/editor/browser/editorBrowser.js';
import { TopBottomDragScrollingOperation } from '../../upstream/src/vs/editor/browser/controller/dragScrolling.js';
import { Gesture } from '../../upstream/src/vs/base/browser/touch.js';
import { HorizontalScrollbar } from '../../upstream/src/vs/base/browser/ui/scrollbar/horizontalScrollbar.js';
import { VerticalScrollbar } from '../../upstream/src/vs/base/browser/ui/scrollbar/verticalScrollbar.js';
import { isMacintosh } from '../../upstream/src/vs/base/common/platform.js';
import { AbstractLineHighlightOverlay } from '../../upstream/src/vs/editor/browser/viewParts/currentLineHighlight/currentLineHighlight.js';
import { ViewOverlays } from '../../upstream/src/vs/editor/browser/view/viewOverlays.js';
import { ViewCursors } from '../../upstream/src/vs/editor/browser/viewParts/viewCursors/viewCursors.js';
import { IndentGuidesOverlay } from '../../upstream/src/vs/editor/browser/viewParts/indentGuides/indentGuides.js';
import { LineNumbersOverlay } from '../../upstream/src/vs/editor/browser/viewParts/lineNumbers/lineNumbers.js';
import { RenderLineInput } from '../../upstream/src/vs/editor/common/viewLayout/viewLineRenderer.js';
import { InlineDecorationType } from '../../upstream/src/vs/editor/common/viewModel/inlineDecorations.js';
import { SelectionsOverlay } from '../../upstream/src/vs/editor/browser/viewParts/selections/selections.js';
import { isHighContrast } from '../../upstream/src/vs/platform/theme/common/theme.js';
import { ViewLine } from '../../upstream/src/vs/editor/browser/viewParts/viewLines/viewLine.js';
import { ViewLines } from '../../upstream/src/vs/editor/browser/viewParts/viewLines/viewLines.js';
import { DecorationsOverviewRuler } from '../../upstream/src/vs/editor/browser/viewParts/overviewRuler/decorationsOverviewRuler.js';
import { OverviewRuler } from '../../upstream/src/vs/editor/browser/viewParts/overviewRuler/overviewRuler.js';
import { WhitespaceOverlay } from '../../upstream/src/vs/editor/browser/viewParts/whitespace/whitespace.js';
import { CodeEditorWidget } from '../../upstream/src/vs/editor/browser/widget/codeEditor/codeEditorWidget.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { IModelDecorationOptions, ITextModel } from '../../upstream/src/vs/editor/common/model.js';
import { BracketMatchingController } from '../../upstream/src/vs/editor/contrib/bracketMatching/browser/bracketMatching.js';
import { EditorExtensionsRegistry } from '../../upstream/src/vs/editor/browser/editorExtensions.js';
import { KeybindingsRegistry } from '../../upstream/src/vs/platform/keybinding/common/keybindingsRegistry.js';
import { MicrotaskDelay } from '../../upstream/src/vs/base/common/symbols.js';
import { FoldingController } from '../../upstream/src/vs/editor/contrib/folding/browser/folding.js';
import { SelectionHighlighter } from '../../upstream/src/vs/editor/contrib/multicursor/browser/multicursor.js';
import { WordHighlighterContribution } from '../../upstream/src/vs/editor/contrib/wordHighlighter/browser/wordHighlighter.js';
import '../../upstream/src/vs/editor/contrib/wordOperations/browser/wordOperations.js';
import { IStandaloneCodeEditor } from '../../upstream/src/vs/editor/standalone/browser/standaloneCodeEditor.js';
import { ScrollType } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { ViewLayout } from '../../upstream/src/vs/editor/common/viewLayout/viewLayout.js';
import { PositionAffinity } from '../../upstream/src/vs/editor/common/model.js';
import { OverviewRulerZone } from '../../upstream/src/vs/editor/common/viewModel/overviewZoneManager.js';
import { ViewContext } from '../../upstream/src/vs/editor/common/viewModel/viewContext.js';
import { ViewLineRenderingData, Viewport } from '../../upstream/src/vs/editor/common/viewModel.js';
import { LinesLayout } from '../../upstream/src/vs/editor/common/viewLayout/linesLayout.js';
import { create, defineTheme } from '../../upstream/src/vs/editor/standalone/browser/standaloneEditor.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { ViewModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelImpl.js';
import { followBeforeTelling, holdWhileFollowing } from '../upstream/editsWithinEdits.js';
import '../upstream/composition.js';
import '../upstream/cutCursors.js';
import { useRuleOfLastLine, useRuleOfWrappedLines } from '../upstream/guideRules.js';
import { deleteLines, recompute } from '../upstream/linesLayout.js';
import { sortByIds } from '../upstream/viewModelLines.js';
import { BuiltinTheme } from '../../upstream/src/vs/editor/standalone/common/standaloneTheme.js';
// The pointers of the option mouseStyle
import '../../upstream/src/vs/editor/contrib/dnd/browser/dnd.css';

/** What the mouse or a finger does at a place from the corner of the editor, or a frame. */
interface MouseStep {
	kind: 'down' | 'move' | 'up' | 'frame' | 'tap' | 'drag' | 'hold';
	/** The milliseconds since the last one. */
	after: number;
	x: number;
	y: number;
	/** 0 is the left button, and 1 the middle one. */
	button: number;
	/** How far a finger drags with each movement. */
	by?: [x: number, y: number][];
	altKey?: boolean;
	ctrlKey?: boolean;
	metaKey?: boolean;
	shiftKey?: boolean;
}

/** One of two editors that show the same text. */
type Which = 'first' | 'other';

interface Step {
	scrollTop?: number;
	scrollLeft?: number;
	reveal?: [line: number, column: number];
	insert?: { at: [line: number, column: number]; text: string };
	remove?: [startLine: number, startColumn: number, endLine: number, endColumn: number];
	options?: object;
	/** A command that folds lines. */
	fold?: string;
	/** Where each selection begins, and where its cursor is. */
	select?: [startLine: number, startColumn: number, line: number, column: number][];
	focus?: boolean;
	/** What happens to the other one of two editors. */
	other?: Pick<Step, 'scrollTop' | 'select' | 'options'>;
	/** What a user types into one of them. */
	type?: { into: Which; text: string };
	/** What a listener does once in the middle of the edit of this step: it adds a text, or scrolls an editor. */
	reply?: { from: Which; on: 'size' | 'cursor' | 'content' } & ({ line: number; text: string } | { scroll: Which; top: number });
	/** `chrome.mjs` presses them in the browser, but for those of the clipboard. */
	keys?: (object | ClipboardKey)[];
	mouse?: MouseStep[];
	/** Texts that are only shown, each in front of a character. */
	inject?: { at: [line: number, column: number]; text: string }[];
	/** All decorations from now on. */
	decorate?: ({ range: [startLine: number, startColumn: number, endLine: number, endColumn: number]; glyphMarginLane?: number } & Omit<IModelDecorationOptions, 'description'>)[];
	/** All zones between the lines from now on. */
	zones?: { line: number; column?: number; lines?: number; pixels?: number; minWidth?: number; sendsClicks: boolean }[];
	/** All widgets from now on. */
	widgets?: { content: ContentWidgetInput[]; overlay: OverlayWidgetInput[]; margin: { line: number; lineCount: number; lane: number; zIndex: number }[] };
	/** A ruler beside the editor, from now on, with other zones of lines and another size. */
	overview?: { width: number; height: number; zones: [startLine: number, endLine: number, lineCount: number, color: string][] };
	/** Other places for some of the widgets. */
	place?: { content: ({ index: number } & ContentWidgetPlace)[]; overlay: { index: number; place: OverlayPlace }[] };
}

interface ContentWidgetPlace {
	/** Without a place it is not shown. */
	at: [line: number, column: number] | null;
	other?: [line: number, column: number];
	preference: ContentWidgetPositionPreference[];
	affinity?: PositionAffinity;
}
interface ContentWidgetInput extends ContentWidgetPlace {
	width: number;
	height: number;
	focusesText: boolean;
	overflows?: boolean;
}
type OverlayPlace = { left: number; top: number } | { corner: OverlayWidgetPositionPreference; stackOrdinal?: number } | null;
interface OverlayWidgetInput {
	place: OverlayPlace;
	width: number;
	height: number;
	minWidth?: number;
	overflows?: boolean;
}

/** The widgets of an editor, each with its element and what VS Code tells of it. */
class Widgets {
	private content: { widget: IContentWidget; place: ContentWidgetPlace; side: ContentWidgetPositionPreference | null }[] = [];
	private overlay: { widget: IOverlayWidget; place: OverlayPlace }[] = [];
	private margin: IGlyphMarginWidget[] = [];
	private contentWidth = 0;

	constructor(private readonly editor: IStandaloneCodeEditor) {
		// Past an edge a drag scrolls. When the mouse comes back over a widget, VS Code goes on
		// with that until it is on the text; the port stops, see port/notes/view.md.
		const drag = (editor as any)._modelData.view._pointerHandler.handler._mouseDownOperation;
		const findPosition = drag._findMousePosition;
		drag._findMousePosition = function (...args: unknown[]) {
			const position = findPosition.apply(this, args);
			if (!position) {
				this._topBottomDragScrolling.stop();
				this._leftRightDragScrolling.stop();
			}
			return position;
		};
	}

	/**
	 * Those of VS Code say in their CSS that they lie above the cursors, which else lie above them.
	 * One that overflows the editor lies above all others here, also above a scrollbar, which
	 * has 11 while it is seen, see port/notes/view.md.
	 */
	private static createElement({ width, height }: { width: number; height: number }, zIndex: number): HTMLElement {
		const element = document.createElement('div');
		element.style.zIndex = `${zIndex}`;
		element.style.width = `${width}px`;
		element.style.height = `${height}px`;
		return element;
	}

	show({ content, overlay, margin }: NonNullable<Step['widgets']>): void {
		this.content.forEach(({ widget }) => this.editor.removeContentWidget(widget));
		this.overlay.forEach(({ widget }) => this.editor.removeOverlayWidget(widget));
		this.content = content.map((place, i) => {
			const element = Widgets.createElement(place, place.overflows ? 12 : 1);
			const entry: Widgets['content'][number] = {
				place,
				side: null,
				widget: {
					getId: () => `content ${i}`,
					getDomNode: () => element,
					getPosition: () => {
						const { at, other, preference, affinity } = entry.place;
						const toPosition = ([lineNumber, column]: [number, number]) => ({ lineNumber, column });
						return at && { position: toPosition(at), secondaryPosition: other && toPosition(other), preference, positionAffinity: affinity };
					},
					suppressMouseDown: place.focusesText,
					allowEditorOverflow: place.overflows,
					afterRender: side => entry.side = side,
				},
			};
			this.editor.addContentWidget(entry.widget);
			return entry;
		});
		this.overlay = overlay.map((input, i) => {
			const element = Widgets.createElement(input, input.overflows ? 13 : 2);
			const entry: Widgets['overlay'][number] = {
				place: input.place,
				widget: {
					getId: () => `overlay ${i}`,
					getDomNode: () => element,
					getPosition: () => {
						const { place } = entry;
						return place && ('corner' in place ? { preference: place.corner, stackOrdinal: place.stackOrdinal } : { preference: place });
					},
					getMinContentWidthInPx: () => input.minWidth ?? 0,
					allowEditorOverflow: input.overflows,
				},
			};
			this.editor.addOverlayWidget(entry.widget);
			Widgets.hideWithoutPlace(entry);
			return entry;
		});
		this.margin.forEach(widget => this.editor.removeGlyphMarginWidget(widget));
		const lineCount = this.editor.getModel()!.getLineCount();
		this.margin = margin.map(({ line, lineCount: count, lane, zIndex }, i) => {
			const element = document.createElement('div');
			const widget: IGlyphMarginWidget = {
				getId: () => `margin ${i}`,
				getDomNode: () => element,
				getPosition: () => ({ lane, zIndex, range: { startLineNumber: Math.min(line, lineCount), startColumn: 1, endLineNumber: Math.min(line + count - 1, lineCount), endColumn: 1 } }),
			};
			this.editor.addGlyphMarginWidget(widget);
			return widget;
		});
	}

	/** VS Code leaves it to the owner to hide an overlay widget or to place it itself then. */
	private static hideWithoutPlace({ widget, place }: Widgets['overlay'][number]): void {
		widget.getDomNode().style.display = place ? '' : 'none';
	}

	place({ content, overlay }: NonNullable<Step['place']>): void {
		for (const { index, ...place } of content) {
			this.content[index].place = place;
			this.editor.layoutContentWidget(this.content[index].widget);
		}
		for (const { index, place } of overlay) {
			const entry = this.overlay[index];
			entry.place = place;
			// VS Code leaves the place at the side that it had before, which then counts too, and
			// one that overflows fixed to the window, see port/notes/view.md.
			const { domNode } = (this.editor as any)._modelData.view._overlayWidgets._widgets[entry.widget.getId()];
			domNode.setLeft('');
			domNode.setRight('');
			domNode.setPosition('absolute');
			this.editor.layoutOverlayWidget(entry.widget);
			Widgets.hideWithoutPlace(entry);
		}
	}

	/** The owner has to ask for the place again when the size can have changed. */
	followWidth(): void {
		const { contentWidth } = this.editor.getLayoutInfo();
		if (contentWidth !== this.contentWidth) {
			this.contentWidth = contentWidth;
			this.content.forEach(({ widget }) => this.editor.layoutContentWidget(widget));
		}
	}

	/** Where those are that are shown. `_widgetsOf` of view_comparison_test.dart does the same. */
	read(box: DOMRect): unknown {
		const rect = (element: HTMLElement) => {
			const { left, top, width, height } = element.getBoundingClientRect();
			return [left - box.left, top - box.top, width, height];
		};
		// Without any room for the text nobody sees one, and the page keeps its last width.
		const hasRoom = this.editor.getLayoutInfo().contentWidth > 0;
		return {
			// The port takes one of the same size.
			window: [window.innerWidth, window.innerHeight],
			content: this.content.flatMap(({ widget, side }, i) => {
				const element = widget.getDomNode();
				return element.hasAttribute('monaco-visible-content-widget') ? [[i, side, ...hasRoom ? rect(element) : []]] : [];
			}),
			// One in the middle has another place at the side, see port/notes/view.md.
			overlay: this.overlay.flatMap(({ widget, place }, i) => {
				const [left, ...others] = rect(widget.getDomNode());
				return !place ? [] : [[i, 'corner' in place && place.corner === OverlayWidgetPositionPreference.TOP_CENTER ? null : left, ...others]];
			}),
			margin: this.margin.flatMap((widget, i) => {
				const place = rect(widget.getDomNode());
				return place[2] && place[3] ? [[i, ...place]] : [];
			}),
		};
	}
}

/** How the decorations of a class look. */
interface Look {
	background?: string;
	line?: string;
	lineWidth?: number;
	sides?: string[];
	hasLinesOutside?: boolean;
	minWidth?: number;
	width?: number;
}

/** Copies, cuts or pastes. A `text` comes from another program just before. */
interface ClipboardKey {
	clipboard: 'copy' | 'cut' | 'paste';
	text?: string;
}

/**
 * What the browser tells of when the user copies, cuts or pastes. With events of
 * our own it never touches the clipboard of the system.
 */
class Clipboard {
	private data = new DataTransfer();

	constructor() {
		// Nothing is known of what an input before this one has copied.
		InMemoryClipboardMetadataManager.INSTANCE.get('');
		InMemoryClipboardMetadataManager.INSTANCE.get('-');
	}

	use({ clipboard: type, text }: ClipboardKey): void {
		if (text !== undefined) {
			this.data = new DataTransfer();
			this.data.setData('text/plain', text);
		}
		const clipboardData = type === 'paste' ? this.data : new DataTransfer();
		document.activeElement?.dispatchEvent(new ClipboardEvent(type, { clipboardData, bubbles: true, cancelable: true }));
		// With nothing to copy the page empties the clipboard. The commands of VS Code
		// leave it as it is, and so does the port.
		if (clipboardData.getData('text/plain')) {
			this.data = clipboardData;
		}
	}

	read(): object {
		const metadata = JSON.parse(this.data.getData('vscode-editor-data') || '{}');
		return {
			text: this.data.getData('text/plain'),
			isFromEmptySelection: !!metadata.isFromEmptySelection,
			isBlock: !!metadata.isBlock,
			multicursorText: metadata.multicursorText ?? null,
		};
	}
}

/** Has the browser press [keys], as a keyboard does. */
const pressKeys = (keys: object[]) => new Promise<void>((resolve, reject) => {
	const page = globalThis as unknown as { keysArePressed(failure: string): void; sendKeys(keys: string): void };
	page.keysArePressed = failure => failure ? reject(new Error(failure)) : resolve();
	page.sendKeys(JSON.stringify(keys));
});

interface Input {
	text: string;
	/** Where its corner is in the window. */
	left?: number;
	top?: number;
	width: number;
	height: number;
	theme: BuiltinTheme;
	colors: Record<string, string>;
	options: object;
	/** A second editor with the same text. */
	other?: { width: number; height: number; options: object };
	looks?: Record<string, Look>;
	/** Of the class for the number of a line. */
	numberLook?: { color: string; background: string };
	steps: Step[];
	/** For each step the places whose distance from the left is asked. */
	places: [line: number, column: number][];
	/** For each step the places from the corner of the editor whose target is asked. */
	points: [x: number, y: number][];
}

// VS Code draws while it scrolls in a drag, and then finds a widget that has come into
// view by that and that nobody has seen. In the port it takes no mouse before the next
// picture, see port/notes/view.md.
let widgetsBeforeDrag: Set<HTMLElement> | undefined;

// The button behind a line that is too long is part of its width. VS Code leaves
// it out if the line is plain ASCII with less than 300 characters, and then does
// not scroll to it. The port always counts it, see port/notes/view.md.
const getWidth = ViewLine.prototype.getWidth;
ViewLine.prototype.getWidth = function (context) {
	// First, as a line remembers that it has been measured.
	const width = getWidth.call(this, context);
	const text = this.getDomNode()?.firstElementChild as HTMLElement | null | undefined;
	return text?.querySelector('.mtkoverflow') ? text.offsetWidth : width;
};

// VS Code takes -1 for "do not scroll", so that it does not reveal a line whose
// surrounding begins exactly there. The port reveals it, see port/notes/view.md.
// For one range nothing else gives -1. Several cursors also get it when they do not fit
// into the view together, and then wherever the view is.
interface Reveals { _computeScrollTopToRevealRange(viewport: Viewport, ...rest: unknown[]): number }
const reveals = ViewLines.prototype as unknown as Reveals;
const computeScrollTop = reveals._computeScrollTopToRevealRange;
reveals._computeScrollTopToRevealRange = function (viewport, ...rest) {
	const topIn = (viewportTop: number) => computeScrollTop.call(this, new Viewport(viewportTop, viewport.left, viewport.width, viewport.height), ...rest);
	const top = topIn(viewport.top);
	const [, , range] = rest;
	return top === -1 && (range || topIn(-1e6) !== -1) ? 0 : top;
};

// When all lines are made anew, as by folding or a change of the layout, VS Code forgets how wide the text is. It tells
// the layout so if room between lines changes then, and the text goes back to its left side. The port waits for the next picture, see port/notes/view.md.
const { onZonesChanged } = ViewLines.prototype;
ViewLines.prototype.onZonesChanged = function (event) {
	return (this as unknown as Columns)._maxLineWidth === 0 || onZonesChanged.call(this, event);
};

// With another `scrollBeyondLastColumn` VS Code scrolls as far as before until something
// else makes it compute the width of the content again. The port does that with the next
// picture, but not before it has scrolled to what it has to show; see port/notes/view.md.
interface Columns {
	_maxLineWidth: number;
	_horizontalRevealRequest: unknown;
	_context: ViewContext;
	_ensureMaxLineWidth(width: number): void;
}
const columns = ViewLines.prototype as unknown as Columns;
const { _ensureMaxLineWidth: ensureMaxLineWidth } = columns;
const { onConfigurationChanged } = ViewLines.prototype;
const haveOtherColumns = new WeakSet<object>();
ViewLines.prototype.onConfigurationChanged = function (event) {
	if (event.hasChanged(EditorOption.scrollBeyondLastColumn)) {
		haveOtherColumns.add(this);
	}
	return onConfigurationChanged.call(this, event);
};
columns._ensureMaxLineWidth = function (width) {
	ensureMaxLineWidth.call(this, width);
	if (!this._horizontalRevealRequest && haveOtherColumns.delete(this)) {
		this._context.viewModel.viewLayout.setMaxLineWidth(this._maxLineWidth);
	}
};

// A limit for the length of a line cuts the indentation of a wrapped line too. VS Code
// draws that in full, see port/notes/view_model.md, so that the button and the end of
// the line are further to the right.
//
// With a theme of high contrast it puts the selected text into an element of its own. If
// a selection ends between a letter and its accent, that parts the two, and Chrome has the
// end behind the letter. While they are in one element it is in front of it, as in the port.
const { renderLine } = ViewLine.prototype;
ViewLine.prototype.renderLine = function (lineNumber, deltaTop, lineHeight, viewportData, sb) {
	const limit = this['_options'].stopRenderingLineAfter;
	const { getViewLineRenderingData, selections } = viewportData;
	const endsHere = isHighContrast(this['_options'].themeType) && selections.some(it => !it.isEmpty() && (it.startLineNumber === lineNumber || it.endLineNumber === lineNumber));
	if (endsHere) {
		const { content } = getViewLineRenderingData.call(viewportData, lineNumber);
		const inFrontOfLetter = ({ lineNumber: line, column }: Position) => {
			while (line === lineNumber && column > 1 && /[\u0300-\u036f]/.test(content.charAt(column - 1))) {
				column--;
			}
			return new Position(line, column);
		};
		const whole = selections.map(it => Selection.fromPositions(inFrontOfLetter(it.getStartPosition()), inFrontOfLetter(it.getEndPosition())));
		Object.assign(viewportData, { selections: whole });
	}
	viewportData.getViewLineRenderingData = number => {
		const data = getViewLineRenderingData.call(viewportData, number);
		return limit === -1 || data.minColumn <= limit + 1 ? data
			: Object.assign(Object.create(ViewLineRenderingData.prototype), data, { minColumn: limit + 1 });
	};
	try {
		return renderLine.call(this, lineNumber, deltaTop, lineHeight, viewportData, sb);
	} finally {
		viewportData.getViewLineRenderingData = getViewLineRenderingData;
		Object.assign(viewportData, { selections });
	}
};

// VS Code compares the lists of rulers by their objects, so that with a ruler an update of the
// options counts as a change also when it only names what an option is by default. It then scrolls to where the view is, and no longer goes
// back to the place past the end that was asked for when the text gets higher. The port does
// so only when an option has changed.
const { rulers } = EditorOptions;
const validateRulers = rulers.validate;
const knownRulers = new Map<string, IRulerOption>();
rulers.validate = function (input) {
	return validateRulers.call(this, input).map(ruler => {
		const key = `${ruler.column} ${ruler.color}`;
		return knownRulers.get(key) ?? (knownRulers.set(key, ruler), ruler);
	});
};

// VS Code hears of the focus only while the line of the cursor is highlighted with
// it alone, so that the highlight is gone when that is switched on later. The port
// always knows of the focus, see port/notes/view.md.
interface Highlights { _focused: boolean; onFocusChanged(event: { isFocused: boolean }): boolean }
const highlights = AbstractLineHighlightOverlay.prototype as unknown as Highlights;
const onFocusChanged = highlights.onFocusChanged;
highlights.onFocusChanged = function (event) {
	this._focused = event.isFocused;
	return onFocusChanged.call(this, event);
};

// VS Code shows a cursor that is new also without the focus, until something else
// changes. In the port none is there without the focus.
interface Cursors { _onCursorPositionChanged(...args: unknown[]): void; _updateBlinking(): void }
const cursors = ViewCursors.prototype as unknown as Cursors;
const onCursorPositionChanged = cursors._onCursorPositionChanged;
cursors._onCursorPositionChanged = function (...args) {
	onCursorPositionChanged.apply(this, args);
	this._updateBlinking();
};

// A cursor blinks by the clock of the machine, and a slow one would read it while it is
// hidden. In the page no cursor blinks.
(ViewCursors as unknown as { BLINK_INTERVAL: number }).BLINK_INTERVAL = 2 ** 30;

// VS Code takes the selected parts of a line in the order in which the cursors came,
// and leaves out the signs in front of the first of them. With the minimap that is
// not seen, as it puts the same list in order. The port has all signs, see
// port/notes/view.md.
const { onCursorStateChanged } = WhitespaceOverlay.prototype;
WhitespaceOverlay.prototype.onCursorStateChanged = function (event) {
	return onCursorStateChanged.call(this, { ...event, selections: [...event.selections].sort(Range.compareRangesUsingStarts) });
};

// What the canvas of each ruler was told to paint the last time: of that under the scrollbar, and of one beside the
// editor.
const paintedRulers = new WeakMap<HTMLCanvasElement, unknown[]>();
interface Ruler { _render(): void; getDomNode(): HTMLCanvasElement }
for (const { prototype } of [DecorationsOverviewRuler, OverviewRuler]) {
	const ruler = prototype as unknown as Ruler;
	const renderRuler = ruler._render;
	ruler._render = function () {
		const canvas = this.getDomNode();
		const context = canvas.getContext('2d')!;
		let boxes: unknown[] | undefined;
		Object.assign(context, {
			clearRect: () => { boxes = []; },
			fillRect: (...box: number[]) => { (boxes ??= []).push([colorOf(context.fillStyle), ...box]); },
			// Half of the line around it lies outside, and so its pixels are half as strong. The line at the top begins
			// beside the one at the left.
			stroke: () => {
				const color = halfOf(colorOf(context.strokeStyle));
				(boxes ??= []).push([color, 0, 0, 1, canvas.height], [color, 1, 0, canvas.width - 1, 1]);
			},
		});
		renderRuler.call(this);
		if (boxes) {
			paintedRulers.set(canvas, boxes);
		}
	};
}

/** The ruler beside an editor. */
class Overview {
	private readonly ruler: IOverviewRuler;

	/** Each list of zones has a ruler of its own, as the colors of those before would count otherwise. */
	constructor(editor: IStandaloneCodeEditor, private readonly input: NonNullable<Step['overview']>) {
		this.ruler = (editor as unknown as CodeEditorWidget).createOverviewRuler('compared')!;
		this.ruler.setLayout({ top: 0, right: 0, width: input.width, height: input.height });
	}

	/** Its boxes in pixels of the screen, each with its color, as far as they lie in it. */
	read(): unknown {
		// A zone of VS Code stays where it was painted until its owner gives it anew or the ruler or the text gets
		// another height. In the port it stands where its lines are, see port/notes/view.md.
		this.ruler.setZones(this.input.zones.map(([start, end, count, color]) => new OverviewRulerZone(start, end, count, color)));
		const canvas = this.ruler.getDomNode() as HTMLCanvasElement;
		return (paintedRulers.get(canvas) as [string, number, number, number, number][]).flatMap(([color, left, top, width, height]) => {
			const [from, to] = [Math.max(0, top), Math.min(canvas.height, top + height)];
			return width > 0 && from < to ? [[color, left, from, Math.min(width, canvas.width), to]] : [];
		});
	}

	dispose(): void {
		this.ruler.dispose();
	}
}

/** A color of a canvas as the style of an element has it. */
function colorOf(color: string | CanvasGradient | CanvasPattern): string {
	const element = document.createElement('span');
	element.style.color = color as string;
	return element.style.color;
}

/** The same with half of the alpha. */
function halfOf(color: string): string {
	const [red, green, blue, alpha = 1] = color.match(/[\d.]+/g)!.map(Number);
	return `rgba(${red}, ${green}, ${blue}, ${+(Math.round(alpha * 255) / 510).toFixed(3)})`;
}

/**
 * Whether VS Code puts the scrollbars where it means to. With less than no room for the text it gives them a negative
 * width, which the browser drops: they keep the width from before and stand beside the editor, see port/notes/view.md.
 */
const isScrollbarPlaced = (contentWidth: number) => contentWidth >= 0;

/** The size and the place of the ruler, and the boxes on it in pixels of the screen, each with its color. */
function rulerOf(element: HTMLElement, origin: DOMRect, contentWidth: number): unknown {
	const canvas = element.querySelector<HTMLCanvasElement>('canvas.decorationsOverviewRuler')!;
	if (canvas.style.display === 'none') {
		return null;
	}
	const { left, top } = canvas.getBoundingClientRect();
	return [isScrollbarPlaced(contentWidth) ? left - origin.left : null, top - origin.top, canvas.width, canvas.height, paintedRulers.get(canvas)];
}

// In high contrast a cursor has borders at its sides while something is selected.
// They leave nothing of one that is 2 pixels wide; in the port there is always a
// pixel between them.
const wideEnough = document.createElement('style');
wideEnough.textContent = '.monaco-editor.hc-black .has-selection .cursor, .monaco-editor.hc-light .has-selection .cursor { min-width: 3px; }';
document.head.appendChild(wideEnough);

// The mouse of the browser can be in the corner of the page, as it seems to be on Linux, and so over the margin of an
// editor. Then all arrows that fold lines are seen. The port has no mouse there, and what it changes is not compared.
const withoutMouse = document.createElement('style');
withoutMouse.textContent = '.monaco-editor .margin-view-overlays:hover .codicon:is(.codicon-folding-expanded, .codicon-folding-manual-expanded):not(.alwaysShowFoldIcons) { opacity: 0; }';
document.head.append(withoutMouse);

// When the text scrolls while VS Code makes a frame, what is behind the lines was
// prepared for those in view before, and is painted at others. The port prepares
// it again, see port/notes/view.md.
interface Overlays { _dynamicOverlays: { forceShouldRender(): void }[]; prepareRender(context: unknown): void }
const overlays = ViewOverlays.prototype as unknown as Overlays;
const prepareOverlays = overlays.prepareRender;
overlays.prepareRender = function (context) {
	this._dynamicOverlays.forEach(overlay => overlay.forceShouldRender());
	prepareOverlays.call(this, context);
};

// VS Code highlights the guide around the cursor only when that has moved once. The
// port always does, see port/notes/view.md.
const guides = IndentGuidesOverlay.prototype as unknown as { _primaryPosition: Position | null; prepareRender(context: unknown): void };
const prepareGuides = guides.prepareRender;
guides.prepareRender = function (context) {
	this._primaryPosition ??= new Position(1, 1);
	prepareGuides.call(this, context);
};

// With `interval` VS Code shows the number of the last line only if the text has as
// many lines as the view, and that of another line with folded ones. In the port the last
// line always has its number, and no other because of it, see port/notes/view.md.
interface Numbers {
	_renderLineNumbers: RenderLineNumbersType;
	readonly _lastCursorModelPosition: Position;
	_context: { viewModel: { model: { getLineCount(): number }; coordinatesConverter: { convertViewPositionToModelPosition(position: Position): Position } } };
	_getLineRenderLineNumber(viewLineNumber: number): string;
}
const numbers = LineNumbersOverlay.prototype as unknown as Numbers;
const getLineNumber = numbers._getLineRenderLineNumber;
numbers._getLineRenderLineNumber = function (viewLineNumber) {
	const { model, coordinatesConverter } = this._context.viewModel;
	const { lineNumber, column } = coordinatesConverter.convertViewPositionToModelPosition(new Position(viewLineNumber, 1));
	if (this._renderLineNumbers !== RenderLineNumbersType.Interval || column !== 1) {
		return getLineNumber.call(this, viewLineNumber);
	}
	return lineNumber === model.getLineCount() || lineNumber % 10 === 0 || lineNumber === this._lastCursorModelPosition.lineNumber
		? String(lineNumber)
		: '';
};

// VS Code takes a line for one of ASCII when the file has nothing else, also when
// a decoration adds another text to it. It then divides a long one anywhere, also
// inside an emoji. The port asks the text of the line, see port/notes/view.md.
const isBasicASCII = ViewLineRenderingData.isBasicASCII;
ViewLineRenderingData.isBasicASCII = line => isBasicASCII(line, true);

// VS Code measures some lines only 200 ms after it has drawn them, on Linux all of
// them. Until then it scrolls by the width that the text had before. Here it
// measures at once, so that the answer does not depend on the time. Of the lines that a
// drag draws only to find the text at the mouse, before it scrolls on, it takes those
// whose width the port knows without a layout, see port/notes/view.md.
let isDragScrolling = false;
interface Widths {
	updateLineWidths(): void;
	_updateLineWidthsFast(): boolean;
	_ensureMaxLineWidth(width: number): void;
	readonly _context: ViewContext;
	readonly _visibleLines: { getStartLineNumber(): number; getEndLineNumber(): number; getVisibleLine(lineNumber: number): ViewLine };
}
(ViewLines.prototype as unknown as Widths)._updateLineWidthsFast = function () {
	if (!isDragScrolling) {
		this.updateLineWidths();
		return true;
	}
	const { viewLayout, viewModel } = this._context;
	if (viewLayout.getLinesViewportData().endLineNumber === viewModel.getLineCount()) {
		// VS Code does not use what it finds at the mouse then, and the port does not look.
		return true;
	}
	const lines = this._visibleLines;
	for (let lineNumber = lines.getStartLineNumber(); lineNumber <= lines.getEndLineNumber(); lineNumber++) {
		const line = lines.getVisibleLine(lineNumber);
		if (isWidthKnown(line)) {
			this._ensureMaxLineWidth(line.getWidth(null));
		}
	}
	return true;
};

/**
 * Whether the port knows the width of a line without another layout, as `isWidthKnown` in
 * `line_text.dart` says it: of a line that is laid out as one piece, and in a monospace font
 * of one of ASCII or of the letters that `_isLetter` names there.
 */
function isWidthKnown(line: ViewLine): boolean {
	const { input } = (line as unknown as { _renderedViewLine: { input: RenderLineInput } | null })._renderedViewLine ?? {};
	const element = line.getDomNode();
	if (!input || !element) {
		return true;
	}
	const isPlain = input.isBasicASCII && !input.lineDecorations.some(({ type }) => type === InlineDecorationType.Before || type === InlineDecorationType.After);
	return input.useMonospaceOptimizations && (isPlain || /^[\x20-\x7e\xa0\xc0-\xd6\xd8-\xf6\xf8-\u024f\u0388-\u03ce\u0400-\u045f\u1e00-\u1eff]*$/.test(element.textContent!))
		|| isOnePiece(element, input.isBasicASCII);
}

/**
 * Whether the port lays out a line as a whole, by `_PieceBuilder` in `line_text.dart`. Not
 * here is what no input has: characters of full width, and two different signs beside each
 * other after 400 characters without a space, a letter or a digit.
 */
function isOnePiece(line: HTMLElement, isAscii: boolean): boolean {
	let length = 0;
	let last = '\xa0';
	for (const part of line.querySelectorAll<HTMLElement>(':scope > span > span')) {
		if (part.style.width) {
			// Room of a given width, as for the sign of a space
			if (length >= 200) {
				return false;
			}
			length++;
			last = '\xa0';
			continue;
		}
		for (const next of part.textContent!.split('')) {
			const canDivide = isAscii && next === '\u200c' ? false
				: last === '\xa0' ? isAscii || next < '\u0300'
					: last === '\u200c' && isAscii ? true
						: last >= '\x7f' || next >= '\x7f' ? isAscii && length >= 1000
							: length >= 1000 || length >= 400 && /[a-z\d]/i.test(last + next);
			if (length >= 200 && canDivide) {
				return false;
			}
			length++;
			last = next;
		}
	}
	return true;
}

// In the first and the last line in view VS Code takes the corners of a selection from the
// picture before, and what it paints for one covers the corner of another selection that
// begins there. The port only looks at what is selected, see port/notes/view.md.
//
// Where the piece of a selection has no width, as in a row at whose end it begins, VS Code
// still fills the angles towards the row beside it. The port paints nothing, and so does
// the page.
interface CornerRange { width: number; startStyle?: object; endStyle?: object }
interface Corners { _enrichVisibleRangesWithStyle(viewport: unknown, lines: { ranges: CornerRange[] }[], previousFrame: unknown): void }
const selections = SelectionsOverlay.prototype as unknown as Corners;
const findCorners = selections._enrichVisibleRangesWithStyle;
selections._enrichVisibleRangesWithStyle = function (viewport, lines) {
	findCorners.call(this, viewport, lines, null);
	const flat = { top: 2, bottom: 2 };
	for (const range of lines.flatMap(line => line.ranges)) {
		if (range.width === 0) {
			Object.assign(range, { startStyle: flat, endStyle: flat });
		}
	}
};

// A browser scrolls to the element that gets the focus. That of the input stands at
// the cursor, and VS Code scrolls by as much.
const focus = HTMLElement.prototype.focus;
HTMLElement.prototype.focus = function () {
	focus.call(this, { preventScroll: true });
};

// In VS Code the shadow above a text that has been scrolled takes the mouse, so
// that a click on its six pixels does nothing. In the port it hits the line, see
// port/notes/view.md.
const style = document.createElement('style');
style.textContent = '.monaco-editor .scroll-decoration, .asks-for-text [widgetId] { pointer-events: none; }';
document.head.appendChild(style);

// A space whose sign is part of the text is drawn as two characters, the second without a
// width. On the right half of the space the browser gives the place between them, which
// VS Code takes for the left side of the space, see port/notes/view.md. Here it is the right
// side, which is nearer.
const caretRangeFromPoint = document.caretRangeFromPoint;
document.caretRangeFromPoint = function (x, y) {
	const range = caretRangeFromPoint.call(this, x, y);
	const { startContainer: text, startOffset: offset } = range ?? {};
	if (range && text?.parentElement?.matches('.mtkw, .mtkz') && offset! > 0 && text.textContent![offset!] === '\u200c') {
		range.setStart(text, offset! + 1);
	}
	return range;
};

// In the one row of pixels below a zone behind the last line the browser gives a letter
// above the zone, the end of the text or, below some texts, nothing. The port always
// gives the end, as VS Code does a pixel further down.
interface TextHits { _hitTestViewLines(context: any, request: any): IMouseTarget | null }
const textHits = MouseTargetFactory as unknown as TextHits;
const hitText = textHits._hitTestViewLines;
textHits._hitTestViewLines = function (context, request) {
	const target = hitText.call(this, context, request);
	const { viewLayout, viewModel } = context._context;
	const lastLine = viewModel.getLineCount();
	const row = request.mouseVerticalOffset;
	return target && row > viewLayout.getVerticalOffsetAfterLineNumber(lastLine) && viewLayout.isAfterLines(row + 1)
		? request.fulfillContentEmpty(new Position(lastLine, viewModel.getLineMaxColumn(lastLine)))
		: target;
};

// On the button behind a line that is too long VS Code finds the place in front of
// or behind the last character that is shown, the port always the one behind it,
// see port/notes/view.md.
interface Hits { createMouseTargetFromHitTestPosition(context: any, request: any, span: HTMLElement, position: Position, injectedText: unknown): IMouseTarget }
const hits = MouseTargetFactory as unknown as Hits;
const createFromHit = hits.createMouseTargetFromHitTestPosition;
hits.createMouseTargetFromHitTestPosition = function (context, request, span, position, injectedText) {
	const { viewModel } = context._context;
	if (span.classList.contains('mtkoverflow')) {
		const { configuration } = context._context;
		const { lineNumber } = position;
		if (request.mouseContentHorizontalOffset >= context.getLineWidth(lineNumber)) {
			// The first row of pixels below the last line still belongs to it. There the
			// browser gives the end of the button, also when the mouse is right behind it or far
			// beside it.
			return request.fulfillContentEmpty(new Position(lineNumber, viewModel.getLineMaxColumn(lineNumber)));
		}
		// The indentation of a wrapped line has no places.
		const end = new Position(lineNumber, Math.max(configuration.options.get(EditorOption.stopRenderingLineAfter) + 1, viewModel.getLineMinColumn(lineNumber)));
		const injectedText = viewModel.getInjectedTextAt(end);
		const shown = viewModel.normalizePosition(end, PositionAffinity.None);
		if (request.mouseContentHorizontalOffset === context.visibleRangeForPosition(lineNumber, end.column)?.left) {
			// In the first pixel of the button both the button and the character are right.
			return createFromHit.call(this, context, request, span, shown, injectedText);
		}
		return request.fulfillContentText(shown, null, { mightBeForeignElement: !!injectedText, injectedText });
	}
	if (position.lineNumber !== context.getLineNumberAtVerticalOffset(request.mouseVerticalOffset)) {
		// An injected text that wraps. VS Code looks for the mouse in the line above,
		// see port/notes/view.md.
		return request.fulfillContentText(position, null, { mightBeForeignElement: true, injectedText });
	}
	if (request.mouseContentHorizontalOffset === context.getLineWidth(position.lineNumber)) {
		// Exactly at the end of the text. VS Code calls it empty too, but for the row of
		// pixels below the last line.
		return request.fulfillContentEmpty(new Position(position.lineNumber, context._context.viewModel.getLineMaxColumn(position.lineNumber)));
	}
	const target = createFromHit.call(this, context, request, span, position, injectedText);
	if (target.type === MouseTargetType.CONTENT_TEXT && target.range) {
		// VS Code finds the middle of a tab by the characters with which it is drawn, so
		// that the injected text beside it is hit up to half a character too late.
		const { startLineNumber, startColumn, endColumn } = target.range;
		if (viewModel.getLineContent(startLineNumber).slice(startColumn - 1, endColumn - 1) === '\t') {
			const leftOf = (column: number): number => context.visibleRangeForPosition(startLineNumber, column).left;
			const isInFront = request.mouseContentHorizontalOffset - leftOf(startColumn) <= leftOf(endColumn) - request.mouseContentHorizontalOffset;
			const injectedText = viewModel.getInjectedTextAt(new Position(startLineNumber, isInFront ? startColumn : endColumn));
			return { ...target, detail: { mightBeForeignElement: !!injectedText, injectedText } };
		}
	}
	return target;
};

// VS Code gives some lines a wrong height after a deletion or when they have several
// decorations with one, see port/notes/view_model.md. The scenario linesLayout corrects
// it in the same way.
const { onLinesDeleted, changeLineHeights } = LinesLayout.prototype;
let isDeleting = false;
LinesLayout.prototype.onLinesDeleted = function (from, to) {
	if (isDeleting) {
		onLinesDeleted.call(this, from, to);
		return;
	}
	isDeleting = true;
	try {
		deleteLines(this, from, to);
	} finally {
		isDeleting = false;
	}
};
LinesLayout.prototype.changeLineHeights = function (callback) {
	const hasChanged = changeLineHeights.call(this, callback);
	recompute(this);
	return hasChanged;
};

// VS Code counts the last line as high as the others. In the row of pixels at the end
// of one that a decoration makes higher it finds the end of the line, the port what
// is above the mouse. The browser is then asked in the middle of the line, where a
// cursor can lie that does not take the mouse here.
const caretHits = MouseTargetFactory as unknown as { _doHitTestWithCaretRangeFromPoint(context: any, request: any): unknown };
const hitCaret = caretHits._doHitTestWithCaretRangeFromPoint;
caretHits._doHitTestWithCaretRangeFromPoint = function (context, request) {
	const line = context.getLineNumberAtVerticalOffset(request.mouseVerticalOffset);
	const lineHeight = context._context.viewLayout.getLineHeightForLineNumber(line);
	const cursors = [...document.querySelectorAll<HTMLElement>('.cursors-layer > .cursor')];
	// The letters of another line and its button, which are higher than their line, can lie
	// over this one. In the port the mouse is on the line whose room it is in, see
	// port/notes/view.md.
	const { clientY } = request.pos.toClientCoordinates(window);
	const isElsewhere = ({ top, bottom }: DOMRect) => clientY < top || bottom <= clientY;
	const others = [...context.viewDomNode.querySelectorAll('.view-line') as NodeListOf<HTMLElement>].filter(it => isElsewhere(it.getBoundingClientRect()));
	const hidden = [...cursors, ...others];
	hidden.forEach(it => it.style.pointerEvents = 'none');
	try {
		return hitCaret.call(this, Object.create(context, { lineHeight: { value: lineHeight } }), request);
	} finally {
		hidden.forEach(it => it.style.pointerEvents = '');
	}
};

// Beside the element of a cursor VS Code takes the two pixels at its left side, from
// the top of the line, also where no cursor is seen. In the port the whole cursor
// takes the mouse, and only where it is; see port/notes/view.md. A press that gives
// the editor the focus shows its cursors, and VS Code looks for the place once more
// after that. They count here only if they were seen before. VS Code also finds a cursor
// behind the ruler, although it finds no letter there. In the port the mouse is on the
// ruler.
const isSeen = (cursor: HTMLElement) => getComputedStyle(cursor).visibility === 'visible';
let seenBeforePress: Set<HTMLElement> | undefined;
const findSeen = () => new Set([...document.querySelectorAll<HTMLElement>('.cursors-layer > .cursor')].filter(isSeen));

/** The arrows that fold lines. */
const arrowSelector = '.margin-view-overlays .cldr:is([class*=folding-collapsed], [class*=folding-expanded], [class*=folding-manual])';

const widgetOf = (element: Element) => element.closest<HTMLElement>('[widgetId]');
/**
 * What is at a place, from the front to the back, as the port has it. If a widget begins less
 * than half a pixel after the place, Chrome has it there already.
 */
function elementsAt(x: number, y: number): HTMLElement[] {
	// Chrome takes the nearest whole pixel, which can be in the scrollbar below.
	return (document.elementsFromPoint(Math.floor(x), Math.floor(y)) as HTMLElement[]).filter(element => {
		if (element.matches(arrowSelector)) {
			// As wide as what takes the clicks, see folding.css.
			const { left, right } = element.getBoundingClientRect();
			const offset = x - (left + right) / 2;
			const half = 0.625 / 2 * parseFloat(getComputedStyle(element).fontSize);
			// What is nearer to the numbers belongs to the signs of changed lines: a click folds nothing there.
			return Math.max(-half, left + 4 - (left + right) / 2) <= offset && offset < half;
		}
		const place = widgetOf(element)?.getBoundingClientRect();
		return !place || place.left <= x && place.top <= y;
	});
}

/** What is in front there, without a widget that has come into view while a drag scrolls. */
const findAt = (x: number, y: number) => elementsAt(x, y).find(element => {
	const widget = widgetOf(element);
	return !widget || widgetsBeforeDrag?.has(widget) !== false;
}) ?? null;

// VS Code looks for the text in the middle of the line at the mouse, where a widget can be
// that the mouse is not on, or none although it is on one. The port asks at the mouse
// itself, see port/notes/view.md.
const createMouseTarget = MouseTargetFactory.prototype.createMouseTarget;
MouseTargetFactory.prototype.createMouseTarget = function (data, editorPos, pos, relativePos, target) {
	const { clientX, clientY } = pos.toClientCoordinates(window);
	const found = target ?? findAt(clientX, clientY);
	const isBehindRuler = !!found?.closest('.decorationsOverviewRuler');
	const cursors = isBehindRuler ? [] : data.lastViewCursorsRenderData.flatMap(cursor => {
		const { top, bottom, width } = cursor.domNode.getBoundingClientRect();
		const isThere = (seenBeforePress?.has(cursor.domNode) ?? isSeen(cursor.domNode)) && top <= pos.y && pos.y < bottom;
		return isThere ? [{ ...cursor, width, height: Infinity }] : [];
	});
	const widget = found && widgetOf(found);
	document.body.classList.toggle('asks-for-text', !widget);
	try {
		return createMouseTarget.call(this, new PointerHandlerLastRenderData(cursors, null), editorPos, pos, relativePos, widget ?? target);
	} finally {
		document.body.classList.remove('asks-for-text');
	}
};

// VS Code gives a scrollbar whose size was changed that size only when it scrolls, and
// it takes the mouse in its old one until then, see port/notes/view.md.
interface Bar { _updateScrollbarSize(size: number): void; domNode: { setWidth(size: number): void; setHeight(size: number): void } }
for (const { prototype, isVertical } of [{ prototype: VerticalScrollbar.prototype, isVertical: true }, { prototype: HorizontalScrollbar.prototype, isVertical: false }]) {
	const bar = prototype as unknown as Bar;
	const updateSize = bar._updateScrollbarSize;
	bar._updateScrollbarSize = function (size) {
		updateSize.call(this, size);
		if (isVertical) {
			this.domNode.setWidth(size);
		} else {
			this.domNode.setHeight(size);
		}
	};
}

// While the mouse is held above or below the editor, the port looks at the text only
// straight above the mouse, and when there is more of it below. VS Code draws the lines
// each time, and this page would then measure long ones that nobody gets to see.
interface VerticalDrag {
	_execute(): void;
	readonly _context: ViewContext;
	readonly _position: IMouseTargetOutsideEditor;
	readonly _mouseEvent: { readonly relativePos: { readonly x: number } };
	_viewHelper: { renderNow(): void };
	_mouseTargetFactory: { createMouseTarget(renderData: unknown, editorPos: unknown, pos: PageCoordinates, relativePos: unknown, target: HTMLElement | null): unknown };
}
const verticalDrag = TopBottomDragScrollingOperation.prototype as unknown as VerticalDrag;
const executeDrag = verticalDrag._execute;
verticalDrag._execute = function () {
	const { x } = this._mouseEvent.relativePos;
	const isStraightBelow = this._position.outsidePosition === 'below' && x >= 0 && x < this._context.configuration.options.get(EditorOption.layoutInfo).width;
	const { _viewHelper, _mouseTargetFactory } = this;
	if (!isStraightBelow) {
		this._viewHelper = Object.create(_viewHelper, { renderNow: { value: () => { } } });
		this._mouseTargetFactory = { createMouseTarget: () => ({ position: null, element: null }) };
	} else if (x < this._context.configuration.options.get(EditorOption.layoutInfo).contentLeft) {
		// Without an element the browser is asked for the nearest place of a cursor, which is in
		// the decoration of the line also where the mouse is beside it.
		this._mouseTargetFactory = {
			createMouseTarget: (renderData, editorPos, pos, relativePos) => {
				const { clientX, clientY } = pos.toClientCoordinates(window);
				return _mouseTargetFactory.createMouseTarget(renderData, editorPos, pos, relativePos, findAt(clientX, clientY));
			},
		};
	}
	isDragScrolling = true;
	widgetsBeforeDrag = new Set([...document.querySelectorAll<HTMLElement>('[widgetId]')].filter(isSeen));
	try {
		executeDrag.call(this);
	} finally {
		isDragScrolling = false;
		widgetsBeforeDrag = undefined;
		Object.assign(this, { _viewHelper, _mouseTargetFactory });
	}
};

// Something stands beside the editor, as in an application. In an empty page the
// browser finds the text of the editor also from a place beside it.
const surroundings = document.createElement('div');
surroundings.style.cssText = 'position: fixed; inset: 0;';
document.body.appendChild(surroundings);

// VS Code only listens to touches where the browser has them.
window.ontouchstart = null;

// While the mouse does something, the time stands still and no frame comes by itself,
// so that both sides scroll as far.
const RealDate = Date;
let timeAhead = 0;
let stoppedTime: number | undefined;
const now = () => stoppedTime ?? RealDate.now() + timeAhead;
globalThis.Date = class extends RealDate {
	constructor(...values: []) {
		super(...(values.length ? values : [now()]) as []);
	}
	static override now = now;
} as DateConstructor;
const requestFrame = window.requestAnimationFrame.bind(window);
const frames = new Map<number, FrameRequestCallback>();
let lastFrame = 0;
window.requestAnimationFrame = callback => {
	if (!frames.size) {
		requestFrame(runFrame);
	}
	frames.set(++lastFrame, callback);
	return lastFrame;
};
window.cancelAnimationFrame = id => frames.delete(id);

// What a drag would scroll past the end of the text is forgotten, see
// port/notes/view.md.
ViewLayout.prototype.deltaScrollNow = function (left, top) {
	const { scrollLeft, scrollTop } = this.validateScrollPosition({
		scrollLeft: this.getCurrentScrollLeft() + left,
		scrollTop: this.getCurrentScrollTop() + top,
	});
	this.setScrollPosition({ scrollLeft, scrollTop }, ScrollType.Immediate);
};

// A drag ends here with movements by nothing, so that the text does not go on. VS Code then
// still scrolls once more, by nothing, and forgets the place that it was asked for before
// the text became narrower. The port goes on only after a finger that was moving when it
// left, see port/notes/view.md.
(Gesture.prototype as unknown as { inertia(): void }).inertia = () => { };

function runFrame(): void {
	const callbacks = [...frames.values()];
	frames.clear();
	callbacks.forEach(callback => callback(performance.now()));
}

/** Lets a finger tap, drag or hold, and returns where the menu then opens. */
function useFinger(editor: IStandaloneCodeEditor, box: DOMRect, { kind, x, y, by = [] }: MouseStep): unknown {
	if (!isCompared(editor, x, y) || x < editor.getOption(EditorOption.layoutInfo).contentLeft) {
		return null;
	}
	let place = { clientX: box.left + x, clientY: box.top + y };
	const target = elementsAt(place.clientX, place.clientY)[0];
	if (widgetOf(target)) {
		// VS Code gives the text the focus after a tap, see port/notes/view.md.
		return null;
	}
	const send = (type: string, after: number) => {
		stoppedTime! += after;
		const touch = new Touch({ identifier: 1, target, ...place, pageX: place.clientX, pageY: place.clientY });
		const touches = type === 'touchend' ? [] : [touch];
		target.dispatchEvent(new TouchEvent(type, { touches, targetTouches: touches, changedTouches: [touch], bubbles: true, cancelable: true }));
	};
	let menu: unknown = null;
	const listener = editor.onContextMenu(({ target: { position } }) => menu = position && [position.lineNumber, position.column]);
	send('touchstart', 0);
	for (const [dx, dy] of by) {
		place = { clientX: place.clientX + dx, clientY: place.clientY + dy };
		send('touchmove', 16);
	}
	if (kind === 'drag') {
		// It rests before it leaves, so that the text does not go on.
		for (let i = 0; i < 4; i++) {
			send('touchmove', 1000);
		}
	}
	seenBeforePress = findSeen();
	send('touchend', kind === 'hold' ? 700 : 20);
	seenBeforePress = undefined;
	listener.dispose();
	// In VS Code a drag that ends near its start also counts as a hold, see port/notes/view.md.
	return kind === 'hold' ? menu : null;
}

/** Lets the mouse do [steps], and tells after each what is selected and shown. */
function useMouse(editor: IStandaloneCodeEditor, box: DOMRect, steps: MouseStep[]): unknown[] {
	stoppedTime = now();
	let clicks = 0;
	let last: { x: number; y: number; button: number; time: number } | undefined;
	const results = steps.map(step => {
		const { kind, after, x, y, button, by: _, ...keys } = step;
		stoppedTime! += after;
		let menu: unknown = null;
		const place = { clientX: box.left + x, clientY: box.top + y, bubbles: true, cancelable: true, view: window, pointerId: 99, ...keys };
		const buttons = button === 1 ? 4 : 1;
		switch (kind) {
			case 'down': {
				if (!isCompared(editor, x, y)) {
					break;
				}
				if (isMacintosh && button === 0 && keys.ctrlKey) {
					// It opens the menu, and does not count as a click in the port.
					break;
				}
				// As a browser counts them
				const isRepeated = last && last.button === button && stoppedTime! - last.time <= 400 && Math.abs(x - last.x) <= 4 && Math.abs(y - last.y) <= 4;
				clicks = isRepeated ? clicks + 1 : 1;
				last = { x, y, button, time: stoppedTime! };
				const target = elementsAt(place.clientX, place.clientY)[0];
				seenBeforePress = findSeen();
				target.dispatchEvent(new PointerEvent('pointerdown', { ...place, button, buttons }));
				target.dispatchEvent(new MouseEvent('mousedown', { ...place, button, buttons, detail: clicks }));
				seenBeforePress = undefined;
				break;
			}
			case 'move':
				if (!isDragCompared(editor, x, y)) {
					break;
				}
				document.body.dispatchEvent(new PointerEvent('pointermove', { ...place, button: -1, buttons }));
				break;
			case 'up':
				document.body.dispatchEvent(new PointerEvent('pointerup', { ...place, button, buttons: 0 }));
				break;
			case 'frame':
				runFrame();
				break;
			default:
				menu = useFinger(editor, box, step);
		}
		editor.render(true);
		return [
			editor.getSelections()!.map(({ selectionStartLineNumber, selectionStartColumn, positionLineNumber, positionColumn }) => [selectionStartLineNumber, selectionStartColumn, positionLineNumber, positionColumn]),
			editor.getScrollTop(), editor.getScrollLeft(), menu,
		];
	});
	timeAhead = stoppedTime - RealDate.now();
	stoppedTime = undefined;
	return results;
}

// The editor of the port has only the keys of `kTestKeyBindings` here. Those of the contributions are left out: each of
// them brings actions, which the core has not.
const actions = new Set(EditorExtensionsRegistry.getEditorActions().map(it => it.id));
const { getDefaultKeybindings } = KeybindingsRegistry;
KeybindingsRegistry.getDefaultKeybindings = function () {
	return getDefaultKeybindings.call(this).filter(({ command }) => command === null || !actions.has(command));
};

const nextFrame = () => new Promise(resolve => requestAnimationFrame(resolve));

/**
 * The contributions that mark places in the text of an editor by themselves: the brackets at a cursor, the text that
 * is selected and the symbol at the cursor. All of them wait for a pause in what the user does. None comes here by
 * itself: `finishPause` ends it.
 */
class Marks {
	private readonly frames: any;
	private readonly selection: any;
	private readonly symbol: any;
	private readonly folding: any;
	/** What the symbol at the cursor waits with. */
	private waiting: (() => void) | undefined;

	constructor(editor: IStandaloneCodeEditor) {
		this.frames = editor.getContribution(BracketMatchingController.ID);
		this.selection = editor.getContribution(SelectionHighlighter.ID);
		this.symbol = (editor.getContribution(WordHighlighterContribution.ID) as any).wordHighlighter;
		for (const it of [this.frames._updateBracketsSoon, this.selection.updateSoon]) {
			it.cancel();
			it.schedule = () => { };
		}
		this.symbol.runDelayer.cancel();
		this.symbol.runDelayer = {
			trigger: async (task: () => void) => { this.waiting = task; },
			cancel: () => this.waiting = undefined,
			dispose: () => { },
		};
		this.symbol.occurrencesHighlightDelay = 0;
		this.folding = editor.getContribution(FoldingController.ID);
		// The text is looked at as soon as it has changed.
		this.folding.updateDebounceInfo = { get: () => MicrotaskDelay, update: () => MicrotaskDelay };
		if (this.folding.updateScheduler) {
			this.folding.updateScheduler.defaultDelay = MicrotaskDelay;
			this.folding.triggerFoldingModelChanged();
		}
		// VS Code looks only whether the regions are others, not whether they are what is hidden, see
		// port/notes/view_model.md.
		const viewModel = editor._getViewModel() as any;
		const { setHiddenAreas: setAreasOf } = viewModel;
		viewModel.setHiddenAreas = (ranges: Range[], source: unknown) => setAreasOf.call(viewModel, ranges, source, true);
		const lines = viewModel._lines;
		sortByIds(lines);
		const { setHiddenAreas } = lines;
		lines.setHiddenAreas = (ranges: Range[]) => {
			const findVisible = () => lines.modelLineProjections.map((it: { isVisible(): boolean }) => it.isVisible()).join();
			const before = findVisible();
			const areOthers = setHiddenAreas.call(lines, ranges);
			setHiddenAreas.call(lines, []);
			setHiddenAreas.call(lines, ranges);
			return areOthers || findVisible() !== before;
		};
		// The differences that are meant, see port/notes/cursor.md. Without the focus nothing is looked for.
		const { _run } = this.symbol;
		this.symbol._run = async (...args: unknown[]) => editor.hasTextFocus() && _run.apply(this.symbol, args);
		// No mark shares some text with a selection.
		const { _decorations: places } = this.selection;
		const { set } = places;
		places.set = (all: { range: Range }[]) => set.call(places, all.filter(({ range }) =>
			!editor.getSelections()!.some(it => !it.isEmpty() && Range.areIntersecting(it, range))));
	}

	/**
	 * What waits is looked for in the next turn of the event loop. Returns whether something waited, as more can
	 * follow then.
	 */
	finishPause(): boolean {
		const { waiting } = this;
		const { cursorChangedScheduler } = this.folding;
		const isCursorHidden = cursorChangedScheduler?.isScheduled();
		if (isCursorHidden) {
			cursorChangedScheduler.cancel();
			this.folding.revealCursor();
		}
		this.waiting = undefined;
		waiting?.();
		return !!waiting || isCursorHidden;
	}

	/** Shows what needs nobody to answer, for the text and the cursors as they are now. */
	update(): void {
		this.frames._updateBrackets();
		this.selection._update();
	}
}

const nextTurn = () => new Promise(resolve => setTimeout(resolve));

/** What a line shows, without the button behind a line that is too long. */
function textOf(line: HTMLElement): string {
	const copy = line.cloneNode(true) as HTMLElement;
	copy.querySelector('.mtkoverflow')?.remove();
	// What stands for folded lines is a place without a text in the port, see `dotsOf`.
	copy.querySelector('.inline-folded')?.append(' ');
	return copy.textContent!.replace(/[\s·→￫‌]+/g, ' ');
}

/**
 * Where the boxes of the cursors have which color, in pixels of the screen: the
 * rows that are not empty, those that are the same together, each with where its
 * colors begin and end. `_cursorsOf` of view_comparison_test.dart does the same.
 */
function cursorsOf(boxes: HTMLElement[], origin: DOMRect, view: { left: number; right: number; height: number }): unknown {
	const shown = boxes.filter(box => box.checkVisibility({ visibilityProperty: true }));
	const colorAt = colorsOf(shown, origin, '');
	const scale = window.devicePixelRatio;
	const rects = shown.map(box => box.getBoundingClientRect());
	const columns = new Set(rects.flatMap(({ left, right }) => {
		const [from, to] = [Math.max(left - origin.left, view.left) * scale, Math.min(right - origin.left, view.right) * scale].map(Math.round);
		return Array.from({ length: Math.max(0, to - from) }, (_, i) => from + i);
	}));
	const rows = new Set(rects.flatMap(({ top, bottom }) => {
		const [from, to] = [Math.max(top - origin.top, 0) * scale, Math.min(bottom - origin.top, view.height) * scale].map(Math.round);
		return Array.from({ length: Math.max(0, to - from) }, (_, i) => from + i);
	}));
	const byNumber = (a: number, b: number) => a - b;
	const sortedColumns = [...columns].sort(byNumber);
	const result: { from: number; to: number; runs: [number, number, string][] }[] = [];
	for (const y of [...rows].sort(byNumber)) {
		const runs: [number, number, string][] = [];
		for (const x of sortedColumns) {
			const color = colorAt((x + 0.5) / scale - 0.5, (y + 0.5) / scale - 0.5);
			const last = runs.at(-1);
			if (color && last && last[1] === x && last[2] === color) {
				last[1] = x + 1;
			} else if (color) {
				runs.push([x, x + 1, color]);
			}
		}
		const last = result.at(-1);
		if (last && last.to === y && JSON.stringify(last.runs) === JSON.stringify(runs)) {
			last.to = y + 1;
		} else if (runs.length > 0) {
			result.push({ from: y, to: y + 1, runs });
		}
	}
	return result.map(({ from, to, runs }) => [from, to, runs]);
}

/**
 * The color of a box or of a line around one. One that shines through, and that of dots, have an opaque one here that
 * nothing else has: what they make with what is under them cannot be read from the page. `_opaque` of
 * view_comparison_test.dart does the same.
 */
function opaque(color: string, lineStyle?: string): string {
	const [red, green, blue, alpha = 1] = color.match(/[\d.]+/g)!.map(Number);
	return lineStyle === 'dotted' ? `rgb(${255 - red}, ${255 - green}, ${255 - blue})`
		: alpha > 0 && alpha < 1 ? `rgb(${[red, green, blue].map(it => Math.round(it * alpha)).join(', ')})`
			: color;
}

/** The arrows that fold lines, where they are seen: the middle of each and its size. `_marginOf` does the same. */
function arrowsOf(boxes: HTMLElement[], origin: DOMRect, height: number): unknown {
	const round = (value: number) => Math.round(value * 100) / 100;
	return inOrder(boxes).flatMap(box => {
		const { opacity, color, fontSize } = getComputedStyle(box);
		const { left, top, right, bottom } = box.getBoundingClientRect();
		const size = parseFloat(fontSize);
		const [x, y] = [(left + right) / 2 - origin.left, (top + bottom) / 2 - origin.top];
		return opacity === '0' || y + size / 2 <= 0 || y - size / 2 >= height ? []
			: [[/collapsed/.test(box.className), round(x), round(y), round(size), color]];
	});
}

/** The dots behind a line that stand for folded ones, see `_dotsOf`. */
function dotsOf(element: HTMLElement, origin: DOMRect, { left, right }: { left: number; right: number }): unknown {
	return [...element.querySelectorAll('.view-lines > .view-line')].flatMap(line => {
		const box = line.querySelector('.inline-folded')?.getBoundingClientRect();
		const { top, bottom } = line.getBoundingClientRect();
		if (!box || bottom <= origin.top) {
			return [];
		}
		const [from, to] = [Math.max(left, Math.round(box.left - origin.left)), Math.min(right, Math.round(box.right - origin.left))];
		return from < to ? [[Math.round(top - origin.top), from, to]] : [];
	}).sort((a, b) => a[0] - b[0]);
}

/** A class for each look, stronger than what VS Code has for it. */
function styleOf(looks: Record<string, Look>): string {
	return Object.entries(looks).map(([name, look]) => {
		const rules = [
			look.background && `background: ${look.background}`,
			...(look.sides ?? []).map(side => `border-${side}: ${look.lineWidth}px solid ${look.line}`),
			look.line && !look.hasLinesOutside && 'box-sizing: border-box',
		];
		const important = rules.filter(Boolean).map(rule => `${rule} !important;`).join(' ');
		return [
			`.monaco-editor :is(.cdr, .cldr, .cmdr, .cgmr, .blockDecorations-block).${name} { ${important} }`,
			// A sign in the margin is always as wide as its lane.
			`.monaco-editor :is(.cdr, .cldr, .cmdr).${name} { ${look.minWidth ? `min-width: ${look.minWidth}px !important; ` : ''}${look.width ? `width: ${look.width}px !important; ` : ''}}`,
		].join('\n');
	}).join('\n') + `
/* That of the find box has lines in high contrast. */
.monaco-editor .overflow-guard .findMatch { border: none; box-sizing: content-box; }`;
}

/**
 * What the boxes of decorations or of the margin paint: the rows of pixels in which there is something,
 * those that are the same together, each with where its colors begin and end.
 * `_decorationsOf` of view_comparison_test.dart does the same.
 */
function decorationsOf(boxes: HTMLElement[], origin: DOMRect, view: { left: number; right: number; height: number }, editorBackground?: string): unknown {
	const rows = Array.from({ length: view.height }, () => new Array<string | undefined>(view.right).fill(undefined));
	const fill = (left: number, top: number, right: number, bottom: number, color: string) => {
		if (color === 'rgba(0, 0, 0, 0)') {
			return;
		}
		for (let y = Math.max(0, Math.round(top)); y < Math.min(view.height, Math.round(bottom)); y++) {
			for (let x = Math.max(view.left, Math.round(left)); x < Math.min(view.right, Math.round(right)); x++) {
				rows[y][x] = color === editorBackground ? undefined : color;
			}
		}
	};
	for (const box of boxes) {
		const rect = box.getBoundingClientRect();
		const [left, top, right, bottom] = [rect.left - origin.left, rect.top - origin.top, rect.right - origin.left, rect.bottom - origin.top];
		const style = getComputedStyle(box);
		fill(left, top, right, bottom, opaque(style.backgroundColor));
		fill(left, top, right, top + parseFloat(style.borderTopWidth), opaque(style.borderTopColor, style.borderTopStyle));
		fill(left, bottom - parseFloat(style.borderBottomWidth), right, bottom, opaque(style.borderBottomColor, style.borderBottomStyle));
		fill(left, top, left + parseFloat(style.borderLeftWidth), bottom, opaque(style.borderLeftColor, style.borderLeftStyle));
		fill(right - parseFloat(style.borderRightWidth), top, right, bottom, opaque(style.borderRightColor, style.borderRightStyle));
	}
	const result: [number, number, [number, number, string][]][] = [];
	rows.forEach((row, y) => {
		const runs: [number, number, string][] = [];
		for (let x = view.left; x < view.right; x++) {
			const color = row[x];
			const last = runs.at(-1);
			if (color && last && last[1] === x && last[2] === color) {
				last[1] = x + 1;
			} else if (color) {
				runs.push([x, x + 1, color]);
			}
		}
		const last = result.at(-1);
		if (last && last[1] === y && JSON.stringify(last[2]) === JSON.stringify(runs)) {
			last[1] = y + 1;
		} else if (runs.length > 0) {
			result.push([y, y + 1, runs]);
		}
	});
	return result;
}

/** From the top. VS Code puts a line that comes back from a fold behind the others in the document. */
const inOrder = (boxes: HTMLElement[]) => [...boxes].sort((a, b) => a.getBoundingClientRect().top - b.getBoundingClientRect().top);

/** The numbers of the lines: the text of each, where it begins, and its color. */
function numbersOf(boxes: HTMLElement[], origin: DOMRect): unknown {
	const round = (value: number) => Math.round(value * 100) / 100;
	return inOrder(boxes)
		// Not that of a line above the view either, see `lines`
		.filter(box => box.textContent && box.getBoundingClientRect().bottom > origin.top)
		.map(box => {
			const text = document.createRange();
			text.selectNodeContents(box);
			const first = document.createTreeWalker(box, NodeFilter.SHOW_TEXT).nextNode()!;
			text.selectNodeContents(first);
			const { top } = box.getBoundingClientRect();
			return [box.textContent, round(text.getBoundingClientRect().left - origin.left), round(top - origin.top), getComputedStyle(box).color];
		})
		.sort((a, b) => (a[2] as number) - (b[2] as number));
}

/**
 * The signs for spaces and tabs whose middle is in view: `.` for a dot and `>` for an
 * arrow, or the character that is drawn, then where its cell begins and its middle,
 * or for a character the middle of its line, and the color.
 */
function whitespaceOf(element: HTMLElement, origin: DOMRect, spaceWidth: number, view: { left: number; right: number; height: number }): unknown {
	const found: [sign: string, left: number, y: number, color: string][] = [];
	for (const path of element.querySelectorAll<SVGPathElement>('.view-overlays svg > path')) {
		const { left, top } = path.ownerSVGElement!.getBoundingClientRect();
		for (const [, x, y, next, radius] of path.getAttribute('d')!.matchAll(/M ([-\d.]+) ([-\d.]+) ([aL]) ([-\d.]+)/g)) {
			const isDot = next === 'a';
			const start = isDot ? Number(x) + Number(radius) - spaceWidth / 2 : Number(x);
			found.push([isDot ? '.' : '>', left - origin.left + start, top - origin.top + Number(y) - (isDot ? 0 : spaceWidth / 14), getComputedStyle(path).fill]);
		}
	}
	for (const box of element.querySelectorAll<HTMLElement>('.view-overlays .mwh')) {
		const { left } = box.getBoundingClientRect();
		const { top, bottom } = box.parentElement!.getBoundingClientRect();
		// Which arrow it is depends on the fonts of the machine.
		found.push([box.textContent!.replace('\uffeb', '\u2192'), left - origin.left, (top + bottom) / 2 - origin.top, getComputedStyle(box).color]);
	}
	const round = (value: number) => Math.round(value * 10) / 10;
	return found
		.map(([sign, left, y, color]) => [sign, round(left), round(y), color] as const)
		.filter(([, left, y]) => left + spaceWidth / 2 > view.left && left + spaceWidth / 2 < view.right && y > 0 && y < view.height)
		.sort((a, b) => a[2] - b[2] || a[1] - b[1]);
}

/**
 * The guides of the indentation and of pairs of brackets in view: the box of each line
 * that is seen, with its color. The port paints one that goes on in the next line of the
 * text as one box, which its side of the comparison divides.
 */
function guidesOf(element: HTMLElement, origin: DOMRect, view: { left: number; right: number; height: number }): unknown {
	const boxes: { left: number; top: number; right: number; bottom: number; color: string }[] = [];
	for (const guide of element.querySelectorAll<HTMLElement>('.view-overlays .core-guide')) {
		const rect = guide.getBoundingClientRect();
		const [left, top, right, bottom] = [rect.left - origin.left, rect.top - origin.top, rect.right - origin.left, rect.bottom - origin.top].map(Math.round);
		const { boxShadow, borderTopWidth, borderTopColor, borderBottomWidth, borderBottomColor } = getComputedStyle(guide);
		if (borderTopWidth !== '0px') {
			boxes.push({ left, top, right, bottom: top + 1, color: borderTopColor });
		} else if (borderBottomWidth !== '0px') {
			boxes.push({ left, top: bottom - 1, right, bottom, color: borderBottomColor });
		} else if (boxShadow !== 'none') {
			boxes.push({ left, top, right: left + 1, bottom, color: boxShadow.match(/^rgba?\([^)]*\)/)![0] });
		}
	}
	return boxes
		.map(({ left, top, right, bottom, color }) => [Math.max(left, view.left), Math.max(top, 0), Math.min(right, view.right), Math.min(bottom, view.height), color] as const)
		.filter(([left, top, right, bottom]) => left < right && top < bottom)
		.sort((a, b) => a[0] - b[0] || a[1] - b[1] || a[2] - b[2] || a[3] - b[3] || (a[4] < b[4] ? -1 : 1));
}

/** The lines of the option `rulers` in view: where each is, its color, and which part of the height it has. */
function rulersOf(element: HTMLElement, origin: DOMRect, view: { left: number; right: number; height: number }): unknown {
	return [...element.querySelectorAll<HTMLElement>('.view-ruler')]
		.map(ruler => {
			const { left, top, bottom } = ruler.getBoundingClientRect();
			return [Math.round(left - origin.left), Math.max(0, top - origin.top), Math.min(view.height, bottom - origin.top), getComputedStyle(ruler).boxShadow.match(/^rgba?\([^)]*\)/)![0]] as const;
		})
		.filter(([left]) => left >= view.left && left < view.right);
}

/** Where the signs of wrapped lines begin that are in view, and the middle of each line. */
function wrapsOf(element: HTMLElement, origin: DOMRect, view: { left: number; right: number; height: number }): unknown {
	const round = (value: number) => Math.round(value * 10) / 10;
	return [...element.querySelectorAll<HTMLElement>('.view-overlays .wwi')]
		.map(sign => {
			const { left, top, bottom } = sign.getBoundingClientRect();
			return [round(left - origin.left), round((top + bottom) / 2 - origin.top)] as const;
		})
		.filter(([left, middle]) => left >= view.left && left < view.right && middle > 0 && middle < view.height)
		.sort((a, b) => a[1] - b[1]);
}

/** The color that is painted at a pixel, or null for the background of the editor. */
type ColorAt = (x: number, y: number) => string | null;

/**
 * What the boxes behind the text paint, none of which shines through. The angle
 * beside a selection is a box of its color, with one in that of the editor on it,
 * whose round corner leaves the angle free.
 */
function colorsOf(boxes: HTMLElement[], origin: DOMRect, editorBackground: string): ColorAt {
	const painted = boxes.map(box => {
		const { left, top, right, bottom } = box.getBoundingClientRect();
		const style = getComputedStyle(box);
		const numbers = (...names: string[]) => names.map(name => parseFloat(style.getPropertyValue(name)));
		return {
			left: left - origin.left, top: top - origin.top, right: right - origin.left, bottom: bottom - origin.top,
			background: opaque(style.backgroundColor),
			borders: [
				opaque(style.borderLeftColor, style.borderLeftStyle), opaque(style.borderTopColor, style.borderTopStyle),
				opaque(style.borderRightColor, style.borderRightStyle), opaque(style.borderBottomColor, style.borderBottomStyle),
			],
			widths: numbers('border-left-width', 'border-top-width', 'border-right-width', 'border-bottom-width'),
			radii: numbers('border-top-left-radius', 'border-top-right-radius', 'border-bottom-right-radius', 'border-bottom-left-radius'),
		};
	}).reverse();
	return (pixelX, pixelY) => {
		const [x, y] = [pixelX + 0.5, pixelY + 0.5];
		for (const { left, top, right, bottom, background, borders, widths, radii } of painted) {
			if (x < left || x > right || y < top || y > bottom) {
				continue;
			}
			const isCutOff = ([[left, top, 1, 1], [right, top, -1, 1], [right, bottom, -1, -1], [left, bottom, 1, -1]]).some(([cornerX, cornerY, toX, toY], i) => {
				const [dx, dy] = [radii[i] - (x - cornerX) * toX, radii[i] - (y - cornerY) * toY];
				return dx > 0 && dy > 0 && Math.hypot(dx, dy) > radii[i];
			});
			if (isCutOff) {
				continue;
			}
			// Those at the sides are above the others.
			const side = [0, 2, 1, 3].find(i => [x - left, y - top, right - x, bottom - y][i] < widths[i]);
			if (side !== undefined) {
				return borders[side];
			}
			if (background !== 'rgba(0, 0, 0, 0)') {
				return background === editorBackground ? null : background;
			}
		}
		return null;
	};
}

/**
 * What is painted behind a line from [top] to [bottom]: the colors of the row in
 * its middle, each with where it ends, and for each color how high it is and
 * how its corners are. `backgroundsOf` of view_comparison_test.dart does the same.
 */
function backgroundsOf(colorAt: ColorAt, line: { top: number; bottom: number; isFirst: boolean; isLast: boolean }, view: { left: number; right: number; height: number }): unknown {
	const { top, bottom, isFirst, isLast } = line;
	const middle = Math.floor((top + bottom) / 2);
	if (middle < 0 || middle >= view.height) {
		return null;
	}
	const runs: { color: string | null; start: number; end: number }[] = [];
	for (let x = view.left; x < view.right; x++) {
		const color = colorAt(x, middle);
		const last = runs.at(-1);
		if (last && last.color === color) {
			last.end = x + 1;
		} else {
			runs.push({ color, start: x, end: x + 1 });
		}
	}
	return runs.map(({ color, start, end }, i) => {
		if (!color) {
			return [end, null];
		}
		// What is out of view does not show how it ends.
		const hasTop = !isFirst && top >= 0;
		const hasBottom = !isLast && bottom <= view.height;
		const reach = (x: number, last: number) => {
			let y = middle;
			for (const step = Math.sign(last - y); y !== last && colorAt(x, y + step) === color; y += step) { }
			return y;
		};
		const [first, last] = [Math.max(top, 0), Math.min(bottom, view.height) - 1];
		const x = Math.floor((start + end) / 2);
		// Two selections can meet there, with their corners. This place is in none then.
		// Further away it could be in the corner at the end of a narrow one.
		const beside = Math.min(x + 3, end - 1);
		const from = Math.min(reach(x, first), hasTop ? middle : reach(beside, first));
		const to = Math.max(reach(x, last), hasBottom ? middle : reach(beside, last));
		// Where nothing else is beside it: whether the pixel in the corner is painted,
		// and the one beside that.
		const cornersAt = (y: number) => [
			i > 0 && !runs[i - 1].color ? [colorAt(start, y) === color, colorAt(start - 1, y) === color] : null,
			i + 1 < runs.length && !runs[i + 1].color ? [colorAt(end - 1, y) === color, colorAt(end, y) === color] : null,
		];
		// The middle of so narrow a piece lies in its corners.
		const isNarrow = end - start < 6;
		return [end, color, hasTop || !isNarrow ? from : null, hasBottom || !isNarrow ? to : null, hasTop ? cornersAt(from) : null, hasBottom ? cornersAt(to) : null];
	});
}

const targetNames = new Map([
	[MouseTargetType.UNKNOWN, 'unknown'], [MouseTargetType.GUTTER_GLYPH_MARGIN, 'glyphMargin'], [MouseTargetType.GUTTER_LINE_NUMBERS, 'lineNumbers'],
	[MouseTargetType.GUTTER_LINE_DECORATIONS, 'lineDecorations'], [MouseTargetType.CONTENT_TEXT, 'text'], [MouseTargetType.CONTENT_EMPTY, 'empty'],
	[MouseTargetType.CONTENT_VIEW_ZONE, 'zone'], [MouseTargetType.GUTTER_VIEW_ZONE, 'zoneMargin'],
	[MouseTargetType.CONTENT_WIDGET, 'contentWidget'], [MouseTargetType.OVERLAY_WIDGET, 'overlayWidget'],
	[MouseTargetType.SCROLLBAR, 'scrollbar'],
]);

/** Whether both sides can tell what is under the mouse. */
function isCompared(editor: IStandaloneCodeEditor, x: number, y: number): boolean {
	const { width, height, contentLeft, verticalScrollbarWidth, horizontalScrollbarHeight, minimap: { minimapLeft, minimapWidth } } = editor.getLayoutInfo();
	// Whether a scrollbar is seen depends on the time, and the minimap is not ported. In the margin there is never one.
	return x < Math.min(width, Math.max(contentLeft, width - verticalScrollbarWidth)) && y < height - horizontalScrollbarHeight && !(minimapLeft <= x && x < minimapLeft + minimapWidth);
}

/**
 * Whether the mouse is on the ruler under the scrollbar, which is the scrollbar for it whether that is seen or not.
 * Not beside a zone, where the ruler is the zone in VS Code, see port/notes/view.md, and not on an overlay widget,
 * which is in front of the ruler but behind a scrollbar that is seen.
 */
function isOnRuler(editor: IStandaloneCodeEditor, box: DOMRect, x: number, y: number): boolean {
	const { width, height, contentLeft, verticalScrollbarWidth, horizontalScrollbarHeight } = editor.getLayoutInfo();
	const { viewLayout } = editor._getViewModel()!;
	return editor.getOption(EditorOption.overviewRulerLanes) > 0 && contentLeft <= x && width - verticalScrollbarWidth <= x && x < width && y < height - horizontalScrollbarHeight
		&& !viewLayout.getWhitespaceAtVerticalOffset(viewLayout.getCurrentScrollTop() + y)
		&& !elementsAt(box.left + x, box.top + y).some(it => it.closest('.overlayWidgets [widgetId]'));
}

/**
 * The same for a drag. Past an edge it is only asked where the mouse is to the side
 * of it: below the text VS Code looks at what is straight above the mouse.
 */
function isDragCompared(editor: IStandaloneCodeEditor, x: number, y: number): boolean {
	const { width, height, verticalScrollbarWidth, horizontalScrollbarHeight, minimap: { minimapLeft, minimapWidth } } = editor.getLayoutInfo();
	const isOnMinimap = minimapLeft <= x && x < minimapLeft + minimapWidth;
	const isOnRightScrollbar = width - verticalScrollbarWidth <= x && x <= width;
	const isOnLowerScrollbar = height - horizontalScrollbarHeight <= y && y <= height;
	return !isOnLowerScrollbar && !(isOnMinimap && y >= 0) && !(isOnRightScrollbar && y > height);
}

/** What VS Code finds under the mouse when it is moved to a place. */
function targetsOf(editor: IStandaloneCodeEditor, box: DOMRect, points: [number, number][], zoneIds: string[]): unknown[] {
	let target: IMouseTarget | undefined;
	const listener = editor.onMouseMove(event => target = event.target);
	const results = points.map(([x, y]) => {
		if (!isCompared(editor, x, y) && !isOnRuler(editor, box, x, y)) {
			return null;
		}
		const place = { clientX: box.left + x, clientY: box.top + y };
		target = undefined;
		elementsAt(place.clientX, place.clientY)[0].dispatchEvent(new MouseEvent('mousemove', { ...place, bubbles: true }));
		if (!target) {
			return 'no event';
		}
		const { type, mouseColumn, position, range } = target;
		const element = elementsAt(place.clientX, place.clientY)[0];
		// The whole text has one pointer here, see port/notes/view.md: also the cursor,
		// and the button behind a line that is too long.
		const isOnText = element.matches('.mtkoverflow, .cursors-layer .cursor');
		// On an arrow that folds lines also where another sign covers it, and on the dots that stand for folded
		// lines in the whole height of the line: a click does the same there, see port/notes/folding.md.
		const places = elementsAt(place.clientX, place.clientY);
		const line = type === MouseTargetType.CONTENT_TEXT || type === MouseTargetType.CONTENT_EMPTY
			? places.find(it => it.matches('.view-line')) ?? null
			: null;
		const dots = line?.querySelector('.inline-folded');
		const isOnDots = !!dots && (({ left, right }) => left <= place.clientX && place.clientX < right)(dots.getBoundingClientRect());
		const arrow = type === MouseTargetType.GUTTER_LINE_DECORATIONS ? places.find(it => it.matches(arrowSelector)) : undefined;
		const { cursor } = isOnDots ? getComputedStyle(dots, ':after')
			: getComputedStyle(isOnText ? editor.getDomNode()!.querySelector('.view-lines')! : arrow ?? element);
		// Elsewhere it is the arrow or, without a word of the editor, that of what is
		// around it, which is the arrow here.
		const pointer = cursor === 'text' || cursor === 'copy' || cursor === 'pointer' ? cursor : 'default';
		const toNumbers = (it: Position | null) => it && [it.lineNumber, it.column];
		const injected = type === MouseTargetType.CONTENT_TEXT ? target.detail.injectedText?.options.content ?? null
			: type === MouseTargetType.CONTENT_VIEW_ZONE || type === MouseTargetType.GUTTER_VIEW_ZONE ? [zoneIds.indexOf(target.detail.viewZoneId), toNumbers(target.detail.positionBefore), toNumbers(target.detail.positionAfter)]
				: type === MouseTargetType.GUTTER_GLYPH_MARGIN ? target.detail.glyphMarginLane ?? null
					: type === MouseTargetType.CONTENT_WIDGET || type === MouseTargetType.OVERLAY_WIDGET ? target.detail
						: null;
		return [targetNames.get(type) ?? type, mouseColumn, position && [position.lineNumber, position.column], range && [range.startLineNumber, range.startColumn, range.endLineNumber, range.endColumn], injected, pointer];
	});
	listener.dispose();
	return results;
}

/** Where an editor stands in the page. */
function createPlace({ width, height, left = 0, top = 0 }: { width: number; height: number; left?: number; top?: number }): HTMLElement {
	const element = document.createElement('div');
	element.style.left = `${left}px`;
	element.style.top = `${top}px`;
	element.style.width = `${width}px`;
	element.style.height = `${height}px`;
	element.style.position = 'relative';
	document.body.appendChild(element);
	return element;
}

/** The lines that are seen, from the top to the bottom. */
function linesOf(element: HTMLElement): { top: number; left: number; height: number; text: string }[] {
	const box = element.getBoundingClientRect();
	return [...element.querySelectorAll<HTMLElement>('.view-lines > .view-line')]
		// VS Code can keep one above the view that it made before the text
		// scrolled in the same frame. Nobody sees it.
		.filter(line => line.getBoundingClientRect().bottom > box.top)
		.map(line => {
			const { top, left, height } = line.getBoundingClientRect();
			return { top: Math.round(top - box.top), left: left - box.left, height, text: textOf(line) };
		})
		.sort((a, b) => a.top - b.top);
}

function selectionsOf(editor: IStandaloneCodeEditor): unknown {
	return editor.getSelections()!.map(it => [it.selectionStartLineNumber, it.selectionStartColumn, it.positionLineNumber, it.positionColumn]);
}

function select(editor: IStandaloneCodeEditor, selections: NonNullable<Step['select']>): void {
	editor.setSelections(selections.map(([selectionStartLineNumber, selectionStartColumn, positionLineNumber, positionColumn]) => ({ selectionStartLineNumber, selectionStartColumn, positionLineNumber, positionColumn })));
}

/** Does the edit of a step, in the middle of which a listener can do another one. */
function editWithReply(editors: Record<Which, IStandaloneCodeEditor>, { type, reply }: Step): void {
	const listeners: { dispose(): void }[] = [];
	if (reply) {
		const { from, on } = reply;
		const model = editors.first.getModel()!;
		let isDone = false;
		const answer = () => {
			if (!isDone) {
				isDone = true;
				if ('scroll' in reply) {
					editors[reply.scroll].setScrollTop(reply.top);
				} else {
					const line = Math.min(reply.line, model.getLineCount());
					model.applyEdits([{ range: { startLineNumber: line, startColumn: 1, endLineNumber: line, endColumn: 1 }, text: reply.text }]);
				}
			}
		};
		listeners.push(on === 'size' ? editors[from].onDidContentSizeChange(answer)
			: on === 'cursor' ? editors[from].onDidChangeCursorPosition(answer)
				: editors[from].onDidChangeModelContent(answer));
	}
	if (type) {
		editors[type.into].trigger('keyboard', 'type', { text: type.text });
	}
	listeners.forEach(it => it.dispose());
}

async function answer(input: Input): Promise<unknown> {
	const element = createPlace(input);
	const looks = document.createElement('style');
	looks.textContent = styleOf(input.looks ?? {}) + (input.numberLook ? `.monaco-editor .line-numbers.n-mark { color: ${input.numberLook.color} !important; background: ${input.numberLook.background}; }` : '');
	document.head.appendChild(looks);
	// The light theme of the page is not quite white, unlike that of VS Code and the port.
	const colors = { ...input.theme === 'vs' && { 'editor.background': '#ffffff' }, ...input.colors };
	defineTheme('compared', { base: input.theme, inherit: true, rules: [], colors });
	const editor = create(element, { value: input.text, theme: 'compared', language: 'plaintext', detectIndentation: false, dragAndDrop: false, fixedOverflowWidgets: true, ...input.options });
	const model = editor.getModel()!;
	const otherElement = input.other && createPlace(input.other);
	const other = otherElement && create(otherElement, { model, theme: 'compared', dragAndDrop: false, ...input.other!.options });
	if (other) {
		// In what order two editors hear of an edit within an edit is one of the
		// differences, see port/notes/model.md.
		followBeforeTelling(model as unknown as TextModel);
		[editor, other].forEach(it => holdWhileFollowing(it._getViewModel() as ViewModel));
	}
	useRuleOfLastLine(model as unknown as TextModel);
	[editor, other].forEach(it => it && useRuleOfWrappedLines(it._getViewModel()!));
	const marks = (other ? [editor, other] : [editor]).map(it => new Marks(it));
	const results: unknown[] = [];
	let decorations: string[] = [];
	let zones: { id: string; domNode: HTMLElement; marginDomNode: HTMLElement }[] = [];
	const widgets = input.steps.some(it => it.widgets) ? new Widgets(editor) : undefined;
	let mouse: unknown[] | undefined;
	let overview: Overview | undefined;
	const finishPauses = async () => {
		// An editor hears a turn later that it has lost the focus.
		await nextTurn();
		while (marks.map(it => it.finishPause()).includes(true)) {
			await nextTurn();
		}
		marks.forEach(it => it.update());
	};
	const read = async () => {
		await finishPauses();
		await nextFrame();
		widgets?.followWidth();
		// Everything again: a change of the scroll position while VS Code renders is
		// forgotten when it has rendered, and a line that came into view is missing
		// until the next scroll. When this render changes the position in its turn, VS Code
		// no longer knows the line at the top either, so it goes on until the position stays.
		for (const it of other ? [editor, other] : [editor]) {
			for (let i = 0, top = NaN; i < 4 && top !== it.getScrollTop(); i++) {
				top = it.getScrollTop();
				it.render(true);
			}
		}
		const layout = editor.getLayoutInfo();
		const box = element.getBoundingClientRect();
		const lines = linesOf(element);
		const colorAt = colorsOf([...element.querySelectorAll<HTMLElement>('.view-overlays .current-line, .view-overlays .cslr, .view-overlays .cdr')], box, getComputedStyle(element.querySelector('.monaco-editor-background')!).backgroundColor);
		results.push({
			text: model.getValue(),
			selections: selectionsOf(editor),
			scrollTop: editor.getScrollTop(),
			scrollLeft: editor.getScrollLeft(),
			scrollWidth: editor.getScrollWidth(),
			scrollHeight: editor.getScrollHeight(),
			contentLeft: layout.contentLeft,
			contentWidth: layout.contentWidth,
			lines,
			backgrounds: lines.map(({ top, height }, i) => backgroundsOf(
				colorAt,
				{ top, bottom: top + height, isFirst: i === 0, isLast: i === lines.length - 1 },
				{ left: layout.contentLeft, right: layout.contentLeft + layout.contentWidth, height: layout.height },
			)),
			decorations: decorationsOf(
				[...element.querySelectorAll<HTMLElement>('.view-overlays .cdr')],
				box,
				{ left: layout.contentLeft, right: layout.contentLeft + layout.contentWidth, height: layout.height },
			),
			whitespace: whitespaceOf(
				element, box, editor.getOption(EditorOption.fontInfo).spaceWidth,
				{ left: layout.contentLeft, right: layout.contentLeft + layout.contentWidth, height: layout.height },
			),
			guides: guidesOf(element, box, { left: layout.contentLeft, right: layout.contentLeft + layout.contentWidth, height: layout.height }),
			ruler: rulerOf(element, box, layout.contentWidth),
			rulers: rulersOf(element, box, { left: layout.contentLeft, right: layout.contentLeft + layout.contentWidth, height: layout.height }),
			wraps: wrapsOf(element, box, { left: layout.contentLeft, right: layout.contentLeft + layout.contentWidth, height: layout.height }),
			// Theirs is the width without the scrollbar, and a negative one is dropped as in `isScrollbarPlaced`.
			blocks: layout.contentWidth < layout.verticalScrollbarWidth
				? null
				: decorationsOf([...element.querySelectorAll<HTMLElement>('.blockDecorations-block')], box, { left: 0, right: input.width, height: layout.height }),
			numbers: numbersOf([...element.querySelectorAll<HTMLElement>('.margin-view-overlays .line-numbers')], box),
			arrows: arrowsOf([...element.querySelectorAll<HTMLElement>(arrowSelector)], box, layout.height),
			dots: dotsOf(element, box, { left: layout.contentLeft, right: layout.contentLeft + layout.contentWidth }),
			margin: decorationsOf(
				[...element.querySelectorAll<HTMLElement>('.margin, .margin-view-overlays :is(.current-line, .cmdr, .cldr, .line-numbers), .glyph-margin-widgets .cgmr')],
				box,
				{ left: 0, right: Math.min(layout.contentLeft, input.width), height: layout.height },
				getComputedStyle(element.querySelector('.monaco-editor-background')!).backgroundColor,
			),
			cursors: cursorsOf(
				[...element.querySelectorAll<HTMLElement>('.cursors-layer > .cursor')],
				box,
				{ left: layout.contentLeft, right: layout.contentLeft + layout.contentWidth, height: layout.height },
			),
			places: input.places.map(([line, column]) => {
				if (line > model.getLineCount()) {
					return null;
				}
				const lastColumn = Math.min(column, model.getLineMaxColumn(line));
				return editor.getOffsetForColumn(line, lastColumn);
			}),
			targets: targetsOf(editor, box, input.points, zones.map(({ id }) => id)),
			zones: zones.flatMap(({ domNode, marginDomNode }, i) => {
				const [text, margin] = [domNode, marginDomNode].map(it => it.getBoundingClientRect());
				return text.height === 0 ? [] : [[i, ...[text, margin].flatMap(it => [it.left - box.left, it.top - box.top, it.width, it.height])]];
			}),
			widgets: widgets?.read(box),
			overview: overview?.read(),
			mouse,
			other: other && { selections: selectionsOf(other), scrollTop: other.getScrollTop(), scrollHeight: other.getScrollHeight(), lines: linesOf(otherElement!) },
		});
	};
	await read();
	const clipboard = new Clipboard();
	for (const step of input.steps) {
		mouse = step.mouse && useMouse(editor, element.getBoundingClientRect(), step.mouse);
		if (step.scrollTop !== undefined) {
			editor.setScrollTop(step.scrollTop);
		}
		if (step.scrollLeft !== undefined) {
			editor.setScrollLeft(step.scrollLeft);
		}
		if (step.reveal) {
			editor.revealPosition({ lineNumber: step.reveal[0], column: step.reveal[1] });
		}
		if (step.insert) {
			const [lineNumber, column] = step.insert.at;
			model.applyEdits([{ range: { startLineNumber: lineNumber, startColumn: column, endLineNumber: lineNumber, endColumn: column }, text: step.insert.text }]);
		}
		if (step.remove) {
			const [startLineNumber, startColumn, endLineNumber, endColumn] = step.remove;
			model.applyEdits([{ range: { startLineNumber, startColumn, endLineNumber, endColumn }, text: '' }]);
		}
		if (step.select) {
			select(editor, step.select);
		}
		if (step.other) {
			const { scrollTop, select: selections, options } = step.other;
			if (scrollTop !== undefined) {
				other!.setScrollTop(scrollTop);
			}
			if (selections) {
				select(other!, selections);
			}
			if (options) {
				other!.updateOptions(options);
			}
		}
		if (step.type) {
			editWithReply({ first: editor, other: other! }, step);
		}
		if (step.inject) {
			model.deltaDecorations([], step.inject.map(({ at: [lineNumber, column], text }) => ({
				range: { startLineNumber: lineNumber, startColumn: column, endLineNumber: lineNumber, endColumn: column },
				options: { description: 'injected', after: { content: text }, showIfCollapsed: true },
			})));
			// When a text that is only shown wraps a line, a zone of VS Code stays at the
			// number of its row until its owner places it again. The port does so itself, see
			// port/notes/view.md.
			editor.changeViewZones(accessor => zones.forEach(({ id }) => accessor.layoutZone(id)));
		}
		if (step.decorate) {
			decorations = model.deltaDecorations(decorations, step.decorate.map(({ range: [startLineNumber, startColumn, endLineNumber, endColumn], glyphMarginLane, ...options }) => ({
				range: { startLineNumber, startColumn, endLineNumber, endColumn },
				options: { description: 'compared', ...options, ...(glyphMarginLane && { glyphMargin: { position: glyphMarginLane } }) },
			})));
		}
		if (step.zones) {
			const { zones: added } = step;
			editor.changeViewZones(accessor => {
				zones.forEach(({ id }) => accessor.removeZone(id));
				zones = added.map(({ line, column, lines, pixels, minWidth, sendsClicks }, ordinal) => {
					const [domNode, marginDomNode] = [document.createElement('div'), document.createElement('div')];
					const id = accessor.addZone({ afterLineNumber: line, afterColumn: column, heightInLines: lines, heightInPx: pixels, minWidthInPx: minWidth, ordinal, suppressMouseDown: sendsClicks, domNode, marginDomNode });
					return { id, domNode, marginDomNode };
				});
			});
		}
		if (step.overview) {
			overview?.dispose();
			overview = new Overview(editor, step.overview);
		}
		if (step.widgets) {
			widgets!.show(step.widgets);
		}
		if (step.place) {
			widgets!.place(step.place);
		}
		if (step.fold) {
			await editor.getAction(step.fold)!.run();
		}
		if (step.focus) {
			editor.focus();
		} else if (step.focus === false) {
			(document.activeElement as HTMLElement | null)?.blur();
		}
		if (step.keys) {
			// With a pause and a frame after each, as at the speed of a person.
			for (const key of step.keys) {
				if ('clipboard' in key) {
					clipboard.use(key);
				} else {
					await pressKeys([key]);
				}
				await finishPauses();
				await nextFrame();
				editor.render(true);
			}
		}
		if (step.options) {
			editor.updateOptions(step.options);
		}
		await read();
		if (step.keys) {
			Object.assign(results[results.length - 1], { clipboard: clipboard.read() });
		}
	}
	const font = editor.getOption(EditorOption.fontInfo);
	overview?.dispose();
	other?.dispose();
	otherElement?.remove();
	editor.dispose();
	model.dispose();
	element.remove();
	looks.remove();
	return {
		width: font.typicalHalfwidthCharacterWidth,
		fullWidth: font.typicalFullwidthCharacterWidth - font.letterSpacing,
		isMonospace: font.isMonospace,
		results,
	};
}

(globalThis as unknown as { answer: typeof answer }).answer = answer;
