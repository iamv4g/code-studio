import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';

export function selection([a0, a1, a2, a3, b0, b1, b2, b3, line, column, direction, omit]: number[]): unknown {
	const a = new Selection(a0, a1, a2, a3);
	const b = new Selection(b0, b1, b2, b3);
	const copy = Selection.liftSelection(a);
	const range = new Range(b0, b1, b2, b3);
	const p = new Position(line, column);
	const left = omit & 1 ? null : [a, b];
	const right = omit & 2 ? null : [copy, b];
	return [
		a,
		a.toString(),
		a.equalsSelection(b),
		a.equalsSelection(copy),
		Selection.selectionsEqual(a, b),
		a.getDirection(),
		a.setEndPosition(line, column),
		a.setStartPosition(line, column),
		a.getPosition(),
		a.getSelectionStart(),
		Selection.fromPositions(p),
		Selection.fromPositions(p, a.getStartPosition()),
		Selection.fromRange(range, direction),
		copy,
		copy === a,
		Selection.selectionsArrEqual(left!, right!),
		Selection.selectionsArrEqual([a], [a, b]),
		Selection.selectionsArrEqual([a, a], [a, b]),
		Selection.selectionsArrEqual([], []),
		Selection.isISelection(a),
		Selection.isISelection(range),
		Selection.isISelection(null),
		Range.isIRange(a),
		Selection.createWithDirection(b0, b1, b2, b3, direction),
		a.equalsRange(b),
		a.plusRange(b),
		a.collapseToStart(),
		a.collapseToEnd(),
		a.delta(1),
	];
}
