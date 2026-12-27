import './browserStandIns.js';
import { CoreEditorCommand, CoreNavigationCommands, EditorScroll_ } from '../../upstream/src/vs/editor/browser/coreCommands.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorState } from '../../upstream/src/vs/editor/common/cursorCommon.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { ScrollType } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { IViewModel } from '../../upstream/src/vs/editor/common/viewModel.js';
import { ViewEventHandler } from '../../upstream/src/vs/editor/common/viewEventHandler.js';
import { ViewCursorStateChangedEvent, ViewRevealRangeRequestEvent } from '../../upstream/src/vs/editor/common/viewEvents.js';
import { describeSelection, describeState } from './cursors.js';
import { createConfigurations, createModel, createViewModel } from './cursorSetup.js';

interface Input {
	text: string;
	height: number;
	settings: Record<string, unknown>;
	maxLineWidth: number;
	folds: [number, number][];
	zones: [number, number][];
	steps: (['scroll' | 'cursor', number, number] | [string, any])[];
}

const commands = new Map(Object.values(CoreNavigationCommands)
	.filter(command => command instanceof CoreEditorCommand)
	.map(command => [(command as CoreEditorCommand<unknown>).id, command as CoreEditorCommand<unknown>]));

// The rule of the port: the last page is that of the view. Upstream takes the number of lines of the text, so that it
// stops too early when lines wrap and too late when lines are folded away. And lines of the text upwards by a negative
// number are those downwards; upstream goes to the end of the last line then, and not to its start.
const editorScroll = CoreNavigationCommands.EditorScroll as unknown as {
	_computeDesiredScrollTop(viewModel: IViewModel, args: EditorScroll_.ParsedArguments): number;
};
const computeDesiredScrollTop = editorScroll._computeDesiredScrollTop;
editorScroll._computeDesiredScrollTop = (viewModel, args) => args.unit === EditorScroll_.Unit.Editor && args.direction === EditorScroll_.Direction.Down
	? viewModel.viewLayout.getVerticalOffsetForLineNumber(viewModel.getLineCount() - viewModel.cursorConfig.pageSize)
	: computeDesiredScrollTop.call(editorScroll, viewModel, args.unit === EditorScroll_.Unit.Line && args.direction === EditorScroll_.Direction.Up && args.value < 0
		? { ...args, direction: EditorScroll_.Direction.Down, value: -args.value }
		: args);

class Log extends ViewEventHandler {
	entries: unknown[] = [];

	override onCursorStateChanged(event: ViewCursorStateChangedEvent): boolean {
		this.entries.push(['cursors', event.modelSelections.map(describeSelection), event.reason]);
		return false;
	}

	override onRevealRangeRequest(event: ViewRevealRangeRequestEvent): boolean {
		this.entries.push(['reveal', event.source, event.minimalReveal, String(event.range), event.verticalType, event.revealHorizontal, event.scrollType]);
		return false;
	}
}

export function scrollCommands(input: Input): unknown {
	const configurations = createConfigurations({});
	const model = createModel(input.text, configurations);
	const { viewModel } = createViewModel(model, input.settings, configurations, input.height);
	const log = new Log();
	viewModel.setHiddenAreas(input.folds.map(([from, to]) => new Range(from, 1, to, 1)));
	viewModel.changeWhitespace(accessor => input.zones.forEach(([line, height]) => accessor.insertWhitespace(line, 0, height, 0)));
	viewModel.viewLayout.setMaxLineWidth(input.maxLineWidth);
	viewModel.addViewEventHandler(log);
	try {
		return input.steps.map(([name, first, second]) => {
			log.entries = [];
			switch (name) {
				case 'scroll':
					viewModel.viewLayout.setScrollPosition({ scrollTop: first, scrollLeft: second }, ScrollType.Immediate);
					break;
				case 'cursor':
					viewModel.setCursorStates('test', CursorChangeReason.NotSet, CursorState.fromModelSelections([
						new Selection(first, second!, first, second!), new Selection(1, 1, 1, 1),
					]));
					break;
				default:
					commands.get(name)!.runCoreEditorCommand(viewModel, { ...first, source: 'test' });
			}
			return [
				viewModel.viewLayout.getCurrentScrollTop(), viewModel.viewLayout.getCurrentScrollLeft(), log.entries,
				viewModel.getCursorStates().map(state => [describeState(state.modelState), describeState(state.viewState)]),
			];
		});
	} finally {
		viewModel.dispose();
		log.dispose();
		model.dispose();
	}
}
