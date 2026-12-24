import './browserStandIns.js';
import { CoreEditorCommand, CoreNavigationCommands } from '../../upstream/src/vs/editor/browser/coreCommands.js';
import { CursorCollection } from '../../upstream/src/vs/editor/common/cursor/cursorCollection.js';
import { CursorContext } from '../../upstream/src/vs/editor/common/cursor/cursorContext.js';
import { CursorMoveCommands } from '../../upstream/src/vs/editor/common/cursor/cursorMoveCommands.js';
import { CursorConfiguration, CursorState, IColumnSelectData, PartialCursorState } from '../../upstream/src/vs/editor/common/cursorCommon.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { TextDirection } from '../../upstream/src/vs/editor/common/model.js';
import { IViewModel } from '../../upstream/src/vs/editor/common/viewModel.js';
import { computeOptions, createConfigurations, createModel, WrappedView } from './cursorSetup.js';
import { describeState } from './cursors.js';

interface Input {
	text: string;
	tabSize: number;
	sticky: boolean;
	merges: boolean;
	height: number;
	width: number;
	indent: number;
	injected: boolean;
	rtl: number;
	visible: [number, number][];
	folds: [number, number][];
	calls: { id: string; args: any }[];
}

const commands = new Map<string, { runCoreEditorCommand(viewModel: IViewModel, args: any): void }>(Object.values(CoreNavigationCommands)
	.filter(command => command instanceof CoreEditorCommand)
	.map(command => [(command as CoreEditorCommand<unknown>).id, command as CoreEditorCommand<unknown>]));
commands.set('editor.action.selectAll', CoreNavigationCommands.SelectAll);

/** Commands that are not in `coreCommands.ts`, but use the same operations. */
const others: Record<string, (viewModel: IViewModel) => PartialCursorState[]> = {
	addCursorDown: viewModel => CursorMoveCommands.addCursorDown(viewModel, viewModel.getCursorStates(), false),
	addCursorDownInText: viewModel => CursorMoveCommands.addCursorDown(viewModel, viewModel.getCursorStates(), true),
	addCursorUp: viewModel => CursorMoveCommands.addCursorUp(viewModel, viewModel.getCursorStates(), false),
	addCursorUpInText: viewModel => CursorMoveCommands.addCursorUp(viewModel, viewModel.getCursorStates(), true),
	expandLineSelection: viewModel => CursorMoveCommands.expandLineSelection(viewModel, viewModel.getCursorStates()),
};

export function cursorCommands(input: Input): unknown {
	const configurations = createConfigurations({});
	const model = createModel(input.text, configurations, { tabSize: input.tabSize });
	const view = new WrappedView(model, input.width, input.indent, input.injected);
	const config = new CursorConfiguration('plaintext', model.getOptions(), {
		options: computeOptions({ stickyTabStops: input.sticky, multiCursorMergeOverlapping: input.merges }, { height: input.height }),
	} as any, configurations);
	const cursors = new CursorCollection(new CursorContext(model, view, view, config));
	const folds = input.folds.map(([start, end]) => new Range(start, 1, end, 1));
	let log: unknown[] = [];
	let columns: IColumnSelectData | null = null;
	let visible = 0;

	/** The line outside of the text for which a command asked. */
	let wanted: number | null = null;
	const getColumn = model.getLineFirstNonWhitespaceColumn.bind(model);
	model.getLineFirstNonWhitespaceColumn = line => {
		if (line < 1 || line > model.getLineCount()) {
			wanted = line;
		}
		return getColumn(line);
	};

	const viewModel = Object.assign(Object.create(view), {
		model,
		cursorConfig: config,
		coordinatesConverter: view,
		getLineLength: (line: number) => view.getLineContent(line).length,
		getTextDirection: (line: number) => line % input.rtl === 0 ? TextDirection.RTL : TextDirection.LTR,
		getHiddenAreas: () => folds,
		getCompletelyVisibleViewRange: () => {
			const [from, to] = input.visible[visible % input.visible.length];
			const start = 1 + from % view.getLineCount();
			const end = Math.min(view.getLineCount(), start + to);
			return new Range(start, view.getLineMinColumn(start), end, view.getLineMaxColumn(end));
		},
		getCursorStates: () => cursors.getAll(),
		getPrimaryCursorState: () => cursors.getPrimaryCursor(),
		getLastAddedCursorIndex: () => cursors.getLastAddedCursorIndex(),
		setCursorStates: (source: string | undefined, reason: CursorChangeReason, states: PartialCursorState[] | null) => {
			const describe = () => JSON.stringify(cursors.getAll().map(({ modelState, viewState }) => [describeState(modelState), describeState(viewState)]));
			const before = describe();
			cursors.setStates(states);
			cursors.normalize();
			columns = null;
			log.push(['set', source || 'keyboard', reason]);
			return before !== describe();
		},
		// As `getCursorColumnSelectData` of `cursor.ts`.
		getCursorColumnSelectData: () => {
			const { selectionStart, position } = cursors.getPrimaryCursor().viewState;
			return columns ?? {
				isReal: false,
				fromViewLineNumber: selectionStart.startLineNumber,
				fromViewVisualColumn: config.visibleColumnFromColumn(view, selectionStart.getStartPosition()),
				toViewLineNumber: position.lineNumber,
				toViewVisualColumn: config.visibleColumnFromColumn(view, position),
			};
		},
		setCursorColumnSelectData: (data: IColumnSelectData) => columns = data,
		revealAllCursors: (source: string | undefined, horizontal: boolean, minimal = false) => log.push(['all', source || 'keyboard', horizontal, minimal]),
		revealTopMostCursor: (source: string | undefined) => log.push(['top', source || 'keyboard']),
		revealBottomMostCursor: (source: string | undefined) => log.push(['bottom', source || 'keyboard']),
	}) as IViewModel;

	// The conditions of the two, which only the service for keys looks at.
	const isEnabled = (id: string) => id === 'cancelSelection' ? cursors.getSelections().some(selection => !selection.isEmpty())
		: id === 'removeSecondaryCursors' ? cursors.getSelections().length > 1
			: true;

	/** An edit that changes nothing, but can be undone. */
	const touch = () => {
		const range = new Range(1, 1, 1, model.getLineMaxColumn(1));
		model.pushEditOperations(null, [{ range, text: model.getValueInRange(range) }], () => null);
	};

	try {
		return input.calls.map(({ id, args }, i) => {
			log = [];
			visible = i;
			touch();
			if (others[id]) {
				viewModel.setCursorStates('api', CursorChangeReason.NotSet, others[id](viewModel));
			} else if (isEnabled(id)) {
				wanted = null;
				try {
					commands.get(id)!.runCoreEditorCommand(viewModel, args ?? {});
				} catch (error) {
					if (wanted === null) {
						throw error;
					}
					// The port goes to the nearest line; see port/notes/cursor.md.
					const line = Math.max(1, Math.min(wanted, model.getLineCount()));
					const state = cursors.getPrimaryCursor().modelState.move(!!args.select, line, getColumn(line), 0);
					const source = args.noHistory ? 'api' : undefined;
					viewModel.setCursorStates(source, CursorChangeReason.Explicit, [CursorState.fromModelState(state)]);
					viewModel.revealAllCursors(source, true);
				}
			}
			touch();
			model.undo();
			const isStep = model.canUndo();
			if (isStep) {
				model.undo();
			}
			const data = viewModel.getCursorColumnSelectData();
			return [
				log, isStep,
				cursors.getAll().map(state => [describeState(state.modelState), describeState(state.viewState)]),
				cursors.getLastAddedCursorIndex(),
				[data.isReal, data.fromViewLineNumber, data.fromViewVisualColumn, data.toViewLineNumber, data.toViewVisualColumn],
			];
		});
	} finally {
		cursors.dispose();
		model.dispose();
	}
}
