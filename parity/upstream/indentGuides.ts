import './browserStandIns.js';
import { HorizontalPosition, IViewLines, RenderingContext } from '../../upstream/src/vs/editor/browser/view/renderingContext.js';
import { IndentGuidesOverlay } from '../../upstream/src/vs/editor/browser/viewParts/indentGuides/indentGuides.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { ScrollType } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { LanguageConfiguration } from '../../upstream/src/vs/editor/common/languages/languageConfiguration.js';
import { ViewCursorStateChangedEvent } from '../../upstream/src/vs/editor/common/viewEvents.js';
import { ViewportData } from '../../upstream/src/vs/editor/common/viewLayout/viewLinesViewportData.js';
import { ViewContext } from '../../upstream/src/vs/editor/common/viewModel/viewContext.js';
import { IColorTheme } from '../../upstream/src/vs/platform/theme/common/themeService.js';
import { createConfigurations, createModel, createViewModel } from './cursorSetup.js';
import { useRuleOfLastLine, useRuleOfWrappedLines } from './guideRules.js';

interface Input {
	text: string;
	tabSize: number;
	indentSize: number;
	offSide: boolean;
	settings: Record<string, unknown>;
	hidden: [from: number, to: number] | null;
	cursors: number[];
	scrollTop: number;
}

/**
 * The guides in the lines in view for each place of the cursor: how far each is to the
 * right, how wide, and its classes. A character of the text is 1000 pixels wide, so
 * that a column of the text is not taken for one of the screen.
 */
export function indentGuides(input: Input): unknown {
	const configurations = createConfigurations({ brackets: [['{', '}'], ['(', ')']], folding: { offSide: input.offSide } } as LanguageConfiguration);
	const model = createModel(input.text, configurations, { tabSize: input.tabSize, indentSize: input.indentSize });
	const { configuration, viewModel } = createViewModel(model, input.settings, configurations);
	useRuleOfLastLine(model);
	useRuleOfWrappedLines(viewModel);
	const overlay = new IndentGuidesOverlay(new ViewContext(configuration, { type: 'dark', getColor() { } } as unknown as IColorTheme, viewModel));
	// Where they end at the side is up to the view.
	(overlay as unknown as { _maxIndentLeft: number })._maxIndentLeft = -1;
	try {
		if (input.hidden) {
			const [from, to] = input.hidden.map(line => 1 + line % model.getLineCount()).sort((a, b) => a - b);
			viewModel.setHiddenAreas([new Range(from, 1, to, 1)]);
		}
		const { viewLayout, coordinatesConverter } = viewModel;
		viewLayout.setScrollPosition({ scrollTop: input.scrollTop }, ScrollType.Immediate);
		return input.cursors.map(offset => {
			const position = coordinatesConverter.convertModelPositionToViewPosition(model.getPositionAt(offset % (model.getValueLength() + 1)));
			const selections = [Selection.fromPositions(position)];
			overlay.onCursorStateChanged(new ViewCursorStateChangedEvent(selections, selections, CursorChangeReason.NotSet));
			const data = new ViewportData([], viewLayout.getLinesViewportData(), viewLayout.getWhitespaceViewportData(), viewModel);
			const lines = { visibleRangeForPosition: ({ column }: Position) => new HorizontalPosition(false, 1000 * column) } as unknown as IViewLines;
			overlay.prepareRender(Object.create(new RenderingContext(viewLayout, data, lines), { scrollWidth: { value: Infinity } }));
			const { startLineNumber, endLineNumber } = data;
			return [startLineNumber, ...Array.from({ length: endLineNumber - startLineNumber + 1 }, (_, i) =>
				[...overlay.render(startLineNumber, startLineNumber + i).matchAll(/class="core-guide ([^"]*)" style="left:([^p]*)px;width:([^p]*)px"/g)]
					.map(([, classes, left, width]) => [classes, Number(left), Number(width)])
			)];
		});
	} finally {
		overlay.dispose();
		viewModel.dispose();
		model.dispose();
	}
}
