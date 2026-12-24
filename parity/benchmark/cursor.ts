import { IdentityCoordinatesConverter } from '../../upstream/src/vs/editor/common/coordinatesConverter.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { getMapForWordSeparators, WordCharacterClassifier } from '../../upstream/src/vs/editor/common/core/wordCharacterClassifier.js';
import { CursorCollection } from '../../upstream/src/vs/editor/common/cursor/cursorCollection.js';
import { ColumnSelection } from '../../upstream/src/vs/editor/common/cursor/cursorColumnSelection.js';
import { CursorContext } from '../../upstream/src/vs/editor/common/cursor/cursorContext.js';
import { MoveOperations } from '../../upstream/src/vs/editor/common/cursor/cursorMoveOperations.js';
import { WordNavigationType, WordOperations } from '../../upstream/src/vs/editor/common/cursor/cursorWordOperations.js';
import { CursorConfiguration, CursorState, SingleCursorState } from '../../upstream/src/vs/editor/common/cursorCommon.js';
import { computeOptions, createConfigurations, createModel, EditorOption } from '../upstream/cursorSetup.js';
import { check, keep, measure } from './measure.js';

const options = computeOptions({ multiCursorLimit: 5 });
let read = 0;
measure('read 4 options', 4, () => {
	read += options.get(EditorOption.multiCursorLimit);
	read += options.get(EditorOption.readOnly) ? 1 : 0;
	read += options.get(EditorOption.wordSeparators).length;
	read += options.get(EditorOption.fontInfo).lineHeight;
});
keep(read);
for (const lines of [2000, 100000]) {
	for (const count of [1, 1000]) {
		measureCursors(lines, count);
	}
}

function measureCursors(lines: number, count: number): void {
	const configurations = createConfigurations({});
	const model = createModel(Array.from({ length: lines }, (_, i) => i % 10 === 0
		? `  // Tính tổng các giá trị ở đây, dòng ${i}`
		: `  const value${i} = compute(${i * 7919 % 10007}, "text");`).join('\n'), configurations);
	const config = new CursorConfiguration('plaintext', model.getOptions(), { options: computeOptions({}) } as any, configurations);
	const cursors = new CursorCollection(new CursorContext(model, model, new IdentityCoordinatesConverter(model), config));
	const step = Math.floor(lines / (count + 1));
	const start = Array.from({ length: count }, (_, i) => new Selection((i + 1) * step + 1, 10, (i + 1) * step + 1, 10));
	const name = `${lines} lines and ${count} cursors: `;

	const moveAll = (move: (state: SingleCursorState) => SingleCursorState) => {
		cursors.setStates(cursors.getAll().map(state => CursorState.fromViewState(move(state.viewState))));
		cursors.normalize();
	};

	// Each of these ends where it started.
	cursors.setSelections(start);
	measure(`${name}right and left`, 2 * count, () => {
		moveAll(state => MoveOperations.moveRight(config, model, state, false, 1));
		moveAll(state => MoveOperations.moveLeft(config, model, state, false, 1));
	});
	measure(`${name}select right and left`, 2 * count, () => {
		moveAll(state => MoveOperations.moveRight(config, model, state, true, 1));
		moveAll(state => MoveOperations.moveLeft(config, model, state, true, 1));
	});
	measure(`${name}down and up`, 2 * count, () => {
		moveAll(state => MoveOperations.moveDown(config, model, state, false, 1));
		moveAll(state => MoveOperations.moveUp(config, model, state, false, 1));
	});
	const moveByWord = (to: (separators: WordCharacterClassifier, position: Position) => Position) => {
		const separators = getMapForWordSeparators(config.wordSeparators, config.wordSegmenterLocales);
		cursors.setStates(cursors.getAll().map(state => CursorState.fromModelSelection(Selection.fromPositions(to(separators, state.modelState.position)))));
		cursors.normalize();
	};
	// Ends where the first one ends.
	measure(`${name}a word right and left`, 2 * count, () => {
		moveByWord((separators, position) => WordOperations.moveWordRight(separators, model, position, WordNavigationType.WordEnd));
		moveByWord((separators, position) => WordOperations.moveWordLeft(separators, model, position, WordNavigationType.WordStartFast, count > 1));
	});
	check(`${name}cursors`, cursors.getSelections().reduce((sum, s) => (sum * 31) % 1000003 + s.startColumn, 0));
	if (count > 1) {
		const doubled = [...start, ...start];
		measure(`${name}set and merge as many equal ones`, count, () => {
			cursors.setSelections(doubled);
			cursors.normalize();
		});
		check(`${name}merged`, cursors.getSelections().length);
		let selected = 0;
		measure(`${name}select columns in as many lines`, count, () => {
			selected += ColumnSelection.columnSelect(config, model, 1, 4, count, 20).viewStates.length;
		});
		keep(selected);
	}
	cursors.dispose();
	model.dispose();
}
