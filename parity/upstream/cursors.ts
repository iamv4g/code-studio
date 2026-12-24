import { IdentityCoordinatesConverter, ICoordinatesConverter } from '../../upstream/src/vs/editor/common/coordinatesConverter.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { AtomicTabMoveOperations } from '../../upstream/src/vs/editor/common/cursor/cursorAtomicMoveOperations.js';
import { CursorCollection } from '../../upstream/src/vs/editor/common/cursor/cursorCollection.js';
import { ColumnSelection, IColumnSelectResult } from '../../upstream/src/vs/editor/common/cursor/cursorColumnSelection.js';
import { CursorContext } from '../../upstream/src/vs/editor/common/cursor/cursorContext.js';
import { MoveOperations } from '../../upstream/src/vs/editor/common/cursor/cursorMoveOperations.js';
import { CursorConfiguration, CursorState, ICursorSimpleModel, SingleCursorState } from '../../upstream/src/vs/editor/common/cursorCommon.js';
import { computeOptions, createConfigurations, createModel, WrappedView } from './cursorSetup.js';

interface Operation {
	kind: number;
	flags: number;
	count: number;
	offsets: number[];
	near: number;
	wild: number[];
	text: string;
}

interface Input {
	text: string;
	tabSize: number;
	sticky: boolean;
	merges: boolean;
	width: number;
	indent: number;
	injected: boolean;
	height: number;
	operations: Operation[];
}

export const describePosition = ({ lineNumber, column }: Position) => [lineNumber, column];
export const describeRange = (range: Range) => [range.startLineNumber, range.startColumn, range.endLineNumber, range.endColumn];
export const describeSelection = (selection: Selection) =>
	[selection.selectionStartLineNumber, selection.selectionStartColumn, selection.positionLineNumber, selection.positionColumn];
export const describeState = (state: SingleCursorState) => [
	...describeRange(state.selectionStart), state.selectionStartKind, state.selectionStartLeftoverVisibleColumns,
	...describePosition(state.position), state.leftoverVisibleColumns, ...describeSelection(state.selection), state.hasSelection(),
];

const describeColumns = (result: IColumnSelectResult) => [
	result.viewStates.map(describeState), result.reversed,
	result.fromLineNumber, result.fromVisualColumn, result.toLineNumber, result.toVisualColumn,
];

export function cursors(input: Input): unknown {
	const configurations = createConfigurations({});
	const model = createModel(input.text, configurations, { tabSize: input.tabSize });
	const wrapped = input.width === 0 ? null : new WrappedView(model, input.width, input.indent, input.injected);
	const view: ICursorSimpleModel = wrapped ?? model;
	const converter: ICoordinatesConverter = wrapped ?? new IdentityCoordinatesConverter(model);
	const createConfig = (stickyTabStops: boolean) => new CursorConfiguration('plaintext', model.getOptions(), {
		options: computeOptions({ stickyTabStops, multiCursorMergeOverlapping: input.merges }, { height: input.height }),
	} as any, configurations);
	let config = createConfig(input.sticky);
	const createContext = () => new CursorContext(model, view, converter, config);
	const collection = new CursorCollection(createContext());

	const trackedCount = () => model.getAllDecorations().length;
	const describe = () => [
		trackedCount(),
		collection.getAll().map(state => [describeState(state.modelState), describeState(state.viewState)]),
		collection.getLastAddedCursorIndex(),
		describePosition(collection.getTopMostViewPosition()),
		describePosition(collection.getBottomMostViewPosition()),
		collection.getViewPositions().map(describePosition),
		collection.getSelections().map(describeSelection),
		collection.getViewSelections().map(describeSelection),
		describeState(collection.getPrimaryCursor().modelState),
	];

	const moveAll = (inView: boolean, move: (model: ICursorSimpleModel, state: SingleCursorState) => SingleCursorState) =>
		collection.setStates(collection.getAll().map(state => inView
			? CursorState.fromViewState(move(view, state.viewState))
			: CursorState.fromModelState(move(model, state.modelState))));

	const selections = ({ offsets, near }: Operation) => {
		const length = model.getValueLength();
		const start = offsets[0] % (length + 1);
		const at = (i: number) => model.getPositionAt(near === 0 ? offsets[i] % (length + 1) : Math.min(length, start + offsets[i] % near));
		const result: Selection[] = [];
		for (let i = 0; i < offsets.length; i += 2) {
			result.push(Selection.fromPositions(at(i), offsets[i + 1] % 3 === 0 ? at(i) : at(i + 1)));
		}
		return result;
	};

	const selectColumns = (wild: number[], flags: number) => {
		const line = (i: number) => 1 + Math.abs(wild[i]) % view.getLineCount();
		let result = ColumnSelection.columnSelect(config, view, line(0), Math.abs(wild[1]) - 1, line(2), Math.abs(wild[flags & 8 ? 1 : 3]) - 1);
		const log = [describeColumns(result)];
		for (const direction of wild.slice(4, 9)) {
			const data = {
				isReal: true,
				fromViewLineNumber: result.fromLineNumber,
				fromViewVisualColumn: result.fromVisualColumn,
				toViewLineNumber: result.toLineNumber,
				toViewVisualColumn: result.toVisualColumn,
			};
			switch (Math.abs(direction) % 6) {
				case 0: result = ColumnSelection.columnSelectLeft(config, view, data); break;
				case 1: result = ColumnSelection.columnSelectRight(config, view, data); break;
				case 2: result = ColumnSelection.columnSelectUp(config, view, data, false); break;
				case 3: result = ColumnSelection.columnSelectDown(config, view, data, false); break;
				case 4: result = ColumnSelection.columnSelectUp(config, view, data, true); break;
				default: result = ColumnSelection.columnSelectDown(config, view, data, true);
			}
			log.push(describeColumns(result));
		}
		collection.setStates(result.viewStates.map(state => CursorState.fromViewState(state)));
		return log;
	};

	const setWildStates = (wild: number[], flags: number) => {
		const state = (i: number) => new SingleCursorState(
			new Range(wild[i], wild[i + 1], wild[i + 2], wild[i + 3]), Math.abs(wild[i]) % 3, Math.abs(wild[i + 1]),
			new Position(wild[i + 4], wild[i + 5]), Math.abs(wild[i + 2]),
		);
		// The view takes only lines that it has.
		const line = (value: number) => 1 + Math.abs(value) % view.getLineCount();
		const viewState = (i: number) => new SingleCursorState(
			new Range(line(wild[i]), wild[i + 1], line(wild[i + 2]), wild[i + 3]), Math.abs(wild[i]) % 3, Math.abs(wild[i + 1]),
			new Position(line(wild[i + 4]), wild[i + 5]), Math.abs(wild[i + 2]),
		);
		collection.setStates([
			(flags & 3) === 0 ? CursorState.fromModelState(state(0))
				: (flags & 3) === 1 ? CursorState.fromViewState(viewState(0))
					: new CursorState(state(0), viewState(0)),
			...(flags & 8 ? [flags & 16 ? new CursorState(state(6), viewState(6)) : CursorState.fromViewState(viewState(6))] : []),
		]);
	};

	const apply = (operation: Operation): unknown => {
		const { flags, count, wild } = operation;
		const select = (flags & 1) !== 0;
		const inView = (flags & 2) !== 0;
		const option = (flags & 8) !== 0;
		let result: unknown = null;
		switch (operation.kind) {
			case 0: case 1: moveAll(inView, (model, state) => MoveOperations.moveLeft(config, model, state, select, count)); break;
			case 2: case 3: moveAll(inView, (model, state) => MoveOperations.moveRight(config, model, state, select, count)); break;
			case 4: moveAll(inView, (model, state) => MoveOperations.moveDown(config, model, state, select, count)); break;
			case 5: moveAll(inView, (model, state) => MoveOperations.moveUp(config, model, state, select, count)); break;
			case 6: moveAll(inView, (model, state) => MoveOperations.translateDown(config, model, state)); break;
			case 7: moveAll(inView, (model, state) => MoveOperations.translateUp(config, model, state)); break;
			case 8: moveAll(inView, (model, state) => MoveOperations.moveToPrevBlankLine(config, model, state, select)); break;
			case 9: moveAll(inView, (model, state) => MoveOperations.moveToNextBlankLine(config, model, state, select)); break;
			case 10: moveAll(inView, (model, state) => MoveOperations.moveToBeginningOfLine(config, model, state, select)); break;
			case 11: moveAll(inView, (model, state) => MoveOperations.moveToEndOfLine(config, model, state, select, option)); break;
			case 12: moveAll(inView, (model, state) => MoveOperations.moveToBeginningOfBuffer(config, model, state, select)); break;
			case 13: moveAll(inView, (model, state) => MoveOperations.moveToEndOfBuffer(config, model, state, select)); break;
			case 14: case 15: case 16: collection.setSelections(selections(operation)); break;
			case 17: result = selectColumns(wild, flags); break;
			case 18: {
				// Edits that overlap when the model has made them valid are refused.
				const ranges: Range[] = [];
				for (const selection of selections(operation)) {
					const valid = model.validateRange(selection);
					if (ranges.every(range => range.getEndPosition().isBefore(valid.getStartPosition()) || valid.getEndPosition().isBefore(range.getStartPosition()))) {
						ranges.push(valid);
					}
				}
				model.applyEdits(ranges.map(range => ({ range, text: operation.text, forceMoveMarkers: option })));
				wrapped?.update();
				const recovered = collection.readSelectionFromMarkers();
				result = recovered.map(describeSelection);
				if (select) {
					collection.setSelections(recovered);
				} else {
					collection.ensureValidState();
				}
				break;
			}
			case 19: setWildStates(wild, flags); break;
			case 20:
				if (option) {
					collection.killSecondaryCursors();
				} else {
					collection.stopTrackingSelections();
					collection.ensureValidState();
					const whileStopped = trackedCount();
					collection.startTrackingSelections();
					result = [whileStopped, ...collection.readSelectionFromMarkers().map(describeSelection)];
				}
				break;
			case 21: {
				const state = collection.getPrimaryCursor();
				const { lineNumber, column } = (inView ? state.viewState : state.modelState).position;
				const target = MoveOperations.vertical(config, inView ? view : model, lineNumber, column, count - 1, lineNumber + wild[0] - 4, select, option ? Math.abs(wild[1]) % 5 : undefined);
				result = [target.lineNumber, target.column, target.leftoverVisibleColumns];
				break;
			}
			case 22:
				config = createConfig(option);
				collection.updateContext(createContext());
				break;
			case 23: {
				const simple = inView ? view : model;
				const line = 1 + Math.abs(wild[0]) % simple.getLineCount();
				const text = simple.getLineContent(line);
				const all: unknown[] = [];
				for (let column = 1; column <= simple.getLineMaxColumn(line); column++) {
					all.push([
						...(column >= simple.getLineMinColumn(line) ? [
							describePosition(MoveOperations.leftPosition(simple, new Position(line, column))),
							describePosition(MoveOperations.rightPosition(simple, line, column)),
						] : []),
						...[0, 1, 2].map(direction => AtomicTabMoveOperations.atomicPosition(text, column - 1, config.tabSize, direction)),
					]);
				}
				result = all;
			}
		}
		if (flags & 4) {
			collection.normalize();
		}
		return result;
	};

	try {
		const log: unknown[] = input.operations.map(operation => [apply(operation), ...describe()]);
		collection.dispose();
		return [...log, trackedCount()];
	} finally {
		model.dispose();
	}
}
