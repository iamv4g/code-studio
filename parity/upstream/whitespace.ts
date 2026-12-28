import './browserStandIns.js';
import { HorizontalPosition, IViewLines, RenderingContext } from '../../upstream/src/vs/editor/browser/view/renderingContext.js';
import { WhitespaceOverlay } from '../../upstream/src/vs/editor/browser/viewParts/whitespace/whitespace.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { ScrollType } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { ViewCursorStateChangedEvent } from '../../upstream/src/vs/editor/common/viewEvents.js';
import { ViewportData } from '../../upstream/src/vs/editor/common/viewLayout/viewLinesViewportData.js';
import { ViewContext } from '../../upstream/src/vs/editor/common/viewModel/viewContext.js';
import { IColorTheme } from '../../upstream/src/vs/platform/theme/common/themeService.js';
import { createConfigurations, createModel, createViewModel } from './cursorSetup.js';

interface Input {
	text: string;
	tabSize: number;
	settings: Record<string, unknown>;
	injected: [offset: number, content: string][];
	selections: number[];
	isReversed: boolean;
	scrollTop: number;
}

/** The column of each sign in the lines in view, and whether it is that of a tab. */
export function whitespace(input: Input): unknown {
	const configurations = createConfigurations({});
	const model = createModel(input.text, configurations, { tabSize: input.tabSize });
	const { configuration, viewModel } = createViewModel(model, { ...input.settings, experimentalWhitespaceRendering: 'font' }, configurations);
	const overlay = new WhitespaceOverlay(new ViewContext(configuration, { type: 'dark', getColor() { } } as unknown as IColorTheme, viewModel));
	try {
		const positionAt = (offset: number) => model.getPositionAt(offset % (model.getValueLength() + 1));
		model.deltaDecorations([], input.injected.map(([offset, content]) => ({
			range: Range.fromPositions(positionAt(offset)),
			options: { description: 'compared', showIfCollapsed: true, after: { content } },
		})));
		const { viewLayout, coordinatesConverter } = viewModel;
		viewLayout.setScrollPosition({ scrollTop: input.scrollTop }, ScrollType.Immediate);
		const places = input.selections.map(offset => coordinatesConverter.convertModelPositionToViewPosition(positionAt(offset))).sort(Position.compare);
		// In the order of the text: in another one upstream leaves signs out, see port/notes/view.md.
		const selections: Selection[] = [];
		for (let i = 0; i + 1 < places.length; i += 2) {
			selections.push(Selection.fromPositions(places[i], places[i + 1]));
		}
		overlay.onCursorStateChanged(new ViewCursorStateChangedEvent(selections, selections, CursorChangeReason.NotSet));
		const data = new ViewportData(selections, viewLayout.getLinesViewportData(), viewLayout.getWhitespaceViewportData(), viewModel);
		// Each column is a pixel wide.
		const lines = { visibleRangeForPosition: ({ column }: Position) => new HorizontalPosition(false, column) } as unknown as IViewLines;
		overlay.prepareRender(new RenderingContext(viewLayout, data, lines));
		const { startLineNumber, endLineNumber } = data;
		return [startLineNumber, ...Array.from({ length: endLineNumber - startLineNumber + 1 }, (_, i) =>
			[...overlay.render(startLineNumber, startLineNumber + i).matchAll(/left:(\d+)px;[^>]*>(.)</g)]
				.map(([, column, sign]) => [Number(column), sign === '\u2192' || sign === '\uffeb'])
		)];
	} finally {
		overlay.dispose();
		viewModel.dispose();
		model.dispose();
	}
}
