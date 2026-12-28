import './browserStandIns.js';
import { IPointerHandlerHelper } from '../../upstream/src/vs/editor/browser/controller/mouseHandler.js';
import { MouseTargetFactory, PointerHandlerLastRenderData } from '../../upstream/src/vs/editor/browser/controller/mouseTarget.js';
import { IMouseTarget, MouseTargetType } from '../../upstream/src/vs/editor/browser/editorBrowser.js';
import { CoordinatesRelativeToEditor, EditorPagePosition, PageCoordinates } from '../../upstream/src/vs/editor/browser/editorDom.js';
import { PartFingerprint } from '../../upstream/src/vs/editor/browser/view/viewPart.js';
import { ViewUserInputEvents } from '../../upstream/src/vs/editor/browser/view/viewUserInputEvents.js';
import { IViewCursorRenderData } from '../../upstream/src/vs/editor/browser/viewParts/viewCursors/viewCursor.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { PositionAffinity } from '../../upstream/src/vs/editor/common/model.js';
import { ScrollType } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { ViewContext } from '../../upstream/src/vs/editor/common/viewModel/viewContext.js';
import { IColorTheme } from '../../upstream/src/vs/platform/theme/common/themeService.js';
import { createConfigurations, createModel, createViewModel } from './cursorSetup.js';

interface Input {
	text: string;
	tabSize: number;
	settings: Record<string, unknown>;
	/** Line, column and text of each. */
	injectedTexts: [number, number, string][];
	/** The line before it, and the height. */
	zones: [number, number][];
	/** The number of each lane, and its line. */
	lanes: [number, number][];
	scroll: [number, number];
	/** The width of a letter. */
	cellWidth: number;
	/** Line, column, width and height of each. */
	cursors: [number, number, number, number][];
	/** Where the mouse is, and whether something lies there above the text. */
	places: { x: number; y: number; part: 'none' | 'scrollbar' | 'lineDecoration' | 'contentWidget' | 'overlayWidget' }[];
}

const size = 100;
const page = {
	body: {}, defaultView: { scrollX: 0, scrollY: 0 } as Record<string, unknown>,
	caretRangeFromPoint: undefined as unknown,
};
page.defaultView.window = page.defaultView;

/** As much of an element as upstream asks for. */
class PagePart {
	readonly nodeType = 1;
	readonly ELEMENT_NODE = 1;
	readonly ownerDocument = page;
	constructor(readonly parentElement: PagePart | null, private readonly fingerprint: PartFingerprint | null, readonly className = '') { }
	get parentNode(): unknown { return this.parentElement ?? page.body; }
	getAttribute(name: string): string | null { return name === 'widgetId' ? 'widget' : this.fingerprint === null ? null : String(this.fingerprint); }
	hasAttribute(name: string): boolean { return name === 'widgetId' && this.className === name; }
	get classList(): unknown { return { contains: (name: string) => this.className === name }; }
	getBoundingClientRect(): unknown { return { left: -Infinity, right: Infinity }; }
}

const editor = new PagePart(null, null);
const guard = new PagePart(editor, PartFingerprint.OverflowGuard);
const margin = new PagePart(guard, PartFingerprint.Margin);
const lineDecoration = new PagePart(margin, null, 'cldr');
const scrollable = new PagePart(guard, PartFingerprint.ScrollableElement);
const slider = new PagePart(scrollable, null, 'slider');
const linesContent = new PagePart(scrollable, null);
const viewLines = new PagePart(linesContent, PartFingerprint.ViewLines);
const viewLine = new PagePart(viewLines, null, 'view-line');
const token = new PagePart(new PagePart(viewLine, null), null);
// The mouse is on something in the widget.
const contentWidget = new PagePart(new PagePart(new PagePart(linesContent, PartFingerprint.ContentWidgets), null, 'widgetId'), null);
const overlayWidget = new PagePart(new PagePart(new PagePart(guard, PartFingerprint.OverlayWidgets), null, 'widgetId'), null);

/** Where the cursor can stand in a line: from the left, one for each column. `parity/lib/scenarios/mouse_target.dart` has the same. */
function placesIn(text: string, cellWidth: number): number[] {
	const places = [0];
	for (let i = 0, left = 0; i < text.length; i++) {
		const code = text.charCodeAt(i);
		left += code === 9 ? 3 * cellWidth : 0xdc00 <= code && code < 0xe000 || 0x300 <= code && code < 0x370 ? 0 : code >= 0x3000 ? 2 * cellWidth : cellWidth;
		places.push(left);
	}
	return places;
}

const names = new Map([
	[MouseTargetType.UNKNOWN, 'unknown'], [MouseTargetType.GUTTER_GLYPH_MARGIN, 'glyphMargin'], [MouseTargetType.GUTTER_LINE_NUMBERS, 'lineNumbers'],
	[MouseTargetType.GUTTER_LINE_DECORATIONS, 'lineDecorations'], [MouseTargetType.GUTTER_VIEW_ZONE, 'zoneInMargin'], [MouseTargetType.CONTENT_TEXT, 'text'],
	[MouseTargetType.CONTENT_EMPTY, 'empty'], [MouseTargetType.CONTENT_VIEW_ZONE, 'zone'], [MouseTargetType.SCROLLBAR, 'scrollbar'],
	[MouseTargetType.CONTENT_WIDGET, 'contentWidget'], [MouseTargetType.OVERLAY_WIDGET, 'overlayWidget'],
]);

export function mouseTarget(input: Input): unknown {
	const { cellWidth } = input;
	const configurations = createConfigurations({});
	const model = createModel(input.text, configurations, { tabSize: input.tabSize });
	const { configuration, viewModel } = createViewModel(model, input.settings, configurations);
	try {
		model.deltaDecorations([], input.injectedTexts.map(([line, column, content]) => {
			const position = model.validatePosition(new Position(1 + line % model.getLineCount(), column));
			return { range: Range.fromPositions(position), options: { description: 'injected', after: { content }, showIfCollapsed: true } };
		}));
		viewModel.changeWhitespace(accessor => input.zones.forEach(([line, height]) => accessor.insertWhitespace(line % (viewModel.getLineCount() + 1), 0, height, 0)));
		viewModel.glyphLanes.reset(model.getLineCount());
		for (const [lane, line] of input.lanes) {
			const lineNumber = 1 + line % model.getLineCount();
			viewModel.glyphLanes.push(lane, new Range(lineNumber, 1, lineNumber, 1));
		}
		const { viewLayout } = viewModel;
		viewLayout.setMaxLineWidth(200);
		viewLayout.setScrollPosition({ scrollTop: input.scroll[0], scrollLeft: input.scroll[1] }, ScrollType.Immediate);

		const placesOf = (line: number) => placesIn(viewModel.getLineContent(line), cellWidth);
		const { contentLeft } = configuration.options.get(EditorOption.layoutInfo);
		const lineAt = (y: number) => viewLayout.getLineNumberAtVerticalOffset(Math.max(0, viewLayout.getCurrentScrollTop() + y));
		const positionAt = (x: number, y: number) => {
			const left = x - contentLeft + viewLayout.getCurrentScrollLeft();
			let column = 1;
			placesOf(lineAt(y)).forEach((place, i, places) => {
				if (Math.abs(place - left) < Math.abs(places[column - 1] - left)) {
					column = i + 1;
				}
			});
			return new Position(lineAt(y), column);
		};
		page.caretRangeFromPoint = (x: number, y: number) =>
			({ startContainer: { nodeType: 3, TEXT_NODE: 3, ELEMENT_NODE: 1, parentNode: token }, startOffset: positionAt(x, y) });
		// In the port the row of pixels below a cursor is not part of it, see
		// port/notes/view.md.
		const cursors = input.cursors.map(([line, column, width, height]) => {
			const lineNumber = 1 + line % viewModel.getLineCount();
			const position = new Position(lineNumber, 1 + column % viewModel.getLineMaxColumn(lineNumber));
			return { domNode: {}, position, contentLeft: Math.round(placesOf(position.lineNumber)[position.column - 1]), width, height: height - 0.001 } as unknown as IViewCursorRenderData;
		});
		const helper = {
			viewDomNode: editor, viewLineHitTestProvider: undefined,
			// As ViewLines has it
			getPositionFromDOMInfo: (_: unknown, { lineNumber, column }: Position) => new Position(lineNumber, Math.max(column, viewModel.getLineMinColumn(lineNumber))),
			visibleRangeForPosition: (line: number, column: number) => ({ left: Math.round(placesOf(line)[column - 1]) }),
			getLineWidth: (line: number) => placesOf(line).at(-1),
		} as unknown as IPointerHandlerHelper;
		const factory = new MouseTargetFactory(new ViewContext(configuration, { type: 'dark' } as unknown as IColorTheme, viewModel), helper);

		const isAfterLines = viewLayout.isAfterLines.bind(viewLayout);
		return input.places.map(({ x, y, part }) => {
			const hit = positionAt(x, y);
			if (viewModel.normalizePosition(hit, PositionAffinity.None).lineNumber !== hit.lineNumber) {
				// An injected text that wraps. Upstream then looks for the mouse in the line above; see port/notes/view.md.
				return null;
			}
			const top = Math.max(0, viewLayout.getCurrentScrollTop() + y);
			// Only in the text and in the one row of pixels below a zone behind the last line.
			// The letter above the zone is there or the end of the text, as the browser says.
			// In the port it is below the lines, as it is upstream a pixel further down.
			const isBelowLastZone = x >= contentLeft && (part === 'none' || part === 'lineDecoration') && !isAfterLines(top) && isAfterLines(top + 1)
				&& top > viewLayout.getVerticalOffsetAfterLineNumber(viewModel.getLineCount()) && viewLayout.getWhitespaceAtVerticalOffset(top) === null;
			viewLayout.isAfterLines = offset => isBelowLastZone || isAfterLines(offset);
			const isBesideLines = viewLayout.isAfterLines(top) || viewLayout.isInTopPadding(top) || viewLayout.isInBottomPadding(top) || viewLayout.getWhitespaceAtVerticalOffset(top) !== null;
			const element = part === 'contentWidget' ? contentWidget : part === 'overlayWidget' ? overlayWidget : part === 'scrollbar' ? slider : x < contentLeft ? part === 'lineDecoration' ? lineDecoration : margin : isBesideLines ? viewLines : viewLine;
			const place = new CoordinatesRelativeToEditor(x, y);
			// The browser finds the element of a cursor, to which its right edge does not
			// belong. Another cursor can begin there.
			const endsHere = ({ contentLeft: left, width }: IViewCursorRenderData) => Number(x - contentLeft + viewLayout.getCurrentScrollLeft() === left + width);
			const data = new PointerHandlerLastRenderData(cursors.toSorted((a, b) => endsHere(a) - endsHere(b)), null);
			const target = factory.createMouseTarget(data, new EditorPagePosition(0, 0, size, size), new PageCoordinates(x, y), place, element as unknown as HTMLElement);
			const describe = (target: IMouseTarget) => {
				const detail = ('detail' in target ? target.detail : {}) as any;
				return [
					names.get(target.type), target.mouseColumn, factory.getMouseColumn(place), String(target.position), String(target.range),
					detail.isAfterLines ?? null, detail.horizontalDistanceToText ?? null, detail.offsetX ?? null, detail.glyphMarginLane ?? null,
					detail.injectedText?.options.content ?? null,
					[detail.afterLineNumber ?? null, String(detail.positionBefore ?? null), String(detail.positionAfter ?? null)],
				];
			};
			return [describe(target), describe(ViewUserInputEvents.convertViewToModelMouseTarget(target, viewModel.coordinatesConverter))];
		});
	} finally {
		viewModel.dispose();
		model.dispose();
	}
}
