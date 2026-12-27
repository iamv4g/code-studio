import { Event } from '../../upstream/src/vs/base/common/event.js';
import { DisposableStore, toDisposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { equals } from '../../upstream/src/vs/base/common/objects.js';
import { IScrollPosition } from '../../upstream/src/vs/base/common/scrollable.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { ConfigurationChangedEvent, EditorOption, editorOptionsRegistry, IComputedEditorOptions } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { FontInfo } from '../../upstream/src/vs/editor/common/config/fontInfo.js';
import { ScrollType } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { CustomLineHeightData } from '../../upstream/src/vs/editor/common/viewLayout/lineHeights.js';
import { ViewLayout } from '../../upstream/src/vs/editor/common/viewLayout/viewLayout.js';
import { IPartialViewLinesViewportData, IViewWhitespaceViewportData, Viewport } from '../../upstream/src/vs/editor/common/viewModel.js';
import { useWidthOfSpaces } from './linesLayout.js';

type Height = [string, number, number, number];
type Settings = Record<string, unknown>;
type Operation =
	| ['options', Settings, number, number, number]
	| ['height']
	| ['inserted' | 'deleted' | 'delta', number, number]
	| ['flushed', number, Height[]]
	| ['heights', Height[]]
	| ['spaces', [number, number, number][]]
	| ['space', number, number, number | null]
	| ['maxLineWidth' | 'overlayWidth' | 'wait', number]
	| ['scroll', number, number | null, number | null];

interface Input {
	lineCount: number;
	heights: Height[];
	settings: Settings;
	width: number;
	height: number;
	lineHeight: number;
	typicalWidth: number;
	operations: Operation[];
	offsets: number[];
	line: number;
}

/** As `EditorConfiguration` does, which needs a browser. */
function compute(settings: Settings, width: number, height: number, lineHeight: number, typicalWidth: number): IComputedEditorOptions {
	const values: unknown[] = [];
	const options = { get: (id: EditorOption) => values[id] } as unknown as IComputedEditorOptions;
	const environment = {
		memory: null, outerWidth: width, outerHeight: height,
		fontInfo: { lineHeight, typicalHalfwidthCharacterWidth: typicalWidth, maxDigitWidth: typicalWidth } as FontInfo,
		extraEditorClassName: '', isDominatedByLongLines: false, viewLineCount: 1, lineNumbersDigitCount: 1,
		emptySelectionClipboard: true, pixelRatio: 1, tabFocusMode: false, inputMode: 'insert' as const,
		accessibilitySupport: 0, glyphMarginDecorationLaneCount: 1, editContextSupported: true,
	};
	for (const option of editorOptionsRegistry) {
		values[option.id] = (option as any).compute(environment, options, option.validate((settings as any)[option.name]));
	}
	return options;
}

const toHeights = (heights: Height[]) => heights.map(height => new CustomLineHeightData(...height));

export function viewLayout(input: Input): unknown {
	const configuration = { options: compute(input.settings, input.width, input.height, input.lineHeight, input.typicalWidth), onDidChange: Event.None };
	let now = 1000;
	let frames: (() => void)[] = [];
	const store = new DisposableStore();
	const { now: realNow } = Date;
	Date.now = () => now;
	try {
		const layout = store.add(new ViewLayout(configuration as unknown as IEditorConfiguration, input.lineCount, toHeights(input.heights), callback => {
			frames.push(callback);
			return toDisposable(() => { frames = frames.filter(other => other !== callback); });
		}));
		useWidthOfSpaces(layout);
		const spaceIds: string[] = [];
		const results: unknown[] = [describe(layout)];
		store.add(layout.onDidScroll(e => results.push([
			'scrolled',
			e.oldWidth, e.oldScrollWidth, e.oldHeight, e.oldScrollHeight, e.oldScrollLeft, e.oldScrollTop,
			e.width, e.scrollWidth, e.height, e.scrollHeight, e.scrollLeft, e.scrollTop,
			e.widthChanged, e.scrollWidthChanged, e.scrollLeftChanged, e.heightChanged, e.scrollHeightChanged, e.scrollTopChanged,
			e.inSmoothScrolling,
		])));
		store.add(layout.onDidContentSizeChange(e => results.push(['size', e.contentWidth, e.contentHeight, e.contentWidthChanged, e.contentHeightChanged])));

		for (const operation of input.operations) {
			switch (operation[0]) {
				case 'options': {
					const before = configuration.options;
					const options = compute(operation[1], operation[2], operation[3], operation[4], input.typicalWidth);
					const changed: boolean[] = [];
					for (const { id } of editorOptionsRegistry) {
						changed[id] = !equals(before.get(id), options.get(id));
					}
					configuration.options = options;
					if (changed.includes(true)) {
						layout.onConfigurationChanged(new ConfigurationChangedEvent(changed));
					}
					break;
				}
				case 'height': layout.onHeightMaybeChanged(); break;
				case 'inserted':
					layout.onLinesInserted(operation[1], operation[2]);
					layout.onHeightMaybeChanged();
					break;
				case 'deleted':
					layout.onLinesDeleted(operation[1], operation[2]);
					layout.onHeightMaybeChanged();
					break;
				case 'flushed':
					layout.onFlushed(operation[1], toHeights(operation[2]));
					layout.onHeightMaybeChanged();
					break;
				case 'heights': {
					const heights = operation[1];
					results.push(layout.changeSpecialLineHeights(accessor => heights.forEach(height => accessor.insertOrChangeCustomLineHeight(...height))));
					break;
				}
				case 'spaces': {
					const spaces = operation[1];
					results.push(layout.changeWhitespace(accessor => spaces.forEach(([line, height, minWidth]) => spaceIds.push(accessor.insertWhitespace(line, 0, height, minWidth)))));
					break;
				}
				case 'space': {
					const [_, index, line, height] = operation;
					if (spaceIds.length === 0) {
						break;
					}
					const [id] = height === null ? spaceIds.splice(index % spaceIds.length, 1) : [spaceIds[index % spaceIds.length]];
					results.push(layout.changeWhitespace(accessor => height === null ? accessor.removeWhitespace(id) : accessor.changeOneWhitespace(id, line, height)));
					break;
				}
				case 'maxLineWidth': layout.setMaxLineWidth(operation[1]); break;
				case 'overlayWidth': layout.setOverlayWidgetsMinWidth(operation[1]); break;
				case 'delta': layout.deltaScrollNow(operation[1], operation[2]); break;
				case 'scroll': {
					const position = { scrollLeft: operation[2] ?? undefined, scrollTop: operation[3] ?? undefined };
					const { scrollLeft, scrollTop }: IScrollPosition = layout.validateScrollPosition(position);
					results.push([scrollLeft, scrollTop]);
					layout.setScrollPosition(position, operation[1] as ScrollType);
					break;
				}
				case 'wait': {
					now += operation[1];
					const callbacks = frames;
					frames = [];
					callbacks.forEach(callback => callback());
					break;
				}
			}
			results.push(describe(layout));
		}

		const { line } = input;
		return [
			...results,
			...input.offsets.map(offset => [
				layout.isAfterLines(offset),
				layout.isInTopPadding(offset),
				layout.isInBottomPadding(offset),
				layout.getLineNumberAtVerticalOffset(offset),
				describeSpace(layout.getWhitespaceAtVerticalOffset(offset)),
				describeLines(layout.getLinesViewportDataAtScrollTop(offset)),
			]),
			describeLines(layout.getLinesViewportData()),
			layout.getWhitespaceViewportData().map(describeSpace),
			layout.getWhitespaces().length,
			...[false, true].flatMap(includeViewZones => [
				layout.getVerticalOffsetForLineNumber(line, includeViewZones),
				layout.getVerticalOffsetAfterLineNumber(line, includeViewZones),
			]),
			layout.getLineHeightForLineNumber(line),
			...layout.getCustomLineHeights().map(({ lineNumber, height }) => [lineNumber, height]),
		];
	} finally {
		Date.now = realNow;
		store.dispose();
	}
}

function describe(layout: ViewLayout): unknown {
	const describeViewport = ({ top, left, width, height }: Viewport) => [top, left, width, height];
	const state = layout.saveState();
	return [
		layout.getContentWidth(),
		layout.getScrollWidth(),
		layout.getContentHeight(),
		layout.getScrollHeight(),
		layout.getCurrentScrollLeft(),
		layout.getCurrentScrollTop(),
		layout.hasPendingScrollAnimation(),
		describeViewport(layout.getCurrentViewport()),
		describeViewport(layout.getFutureViewport()),
		[state.scrollTop, state.scrollTopWithoutViewZones, state.scrollLeft],
	];
}

const describeSpace = (data: IViewWhitespaceViewportData | null) => data && [data.afterLineNumber, data.verticalOffset, data.height];

const describeLines = (data: IPartialViewLinesViewportData) => [
	data.startLineNumber,
	data.endLineNumber,
	data.relativeVerticalOffset,
	data.centeredLineNumber,
	data.completelyVisibleStartLineNumber,
	data.completelyVisibleEndLineNumber,
];
