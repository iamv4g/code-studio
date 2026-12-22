import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';

export function range([a0, a1, a2, a3, b0, b1, b2, b3, line, column, delta, omit]: number[]): unknown {
	const a = new Range(a0, a1, a2, a3);
	const b = new Range(b0, b1, b2, b3);
	const p = new Position(line, column);
	const left = omit & 1 ? null : a;
	const right = omit & 2 ? null : b;
	return [
		a,
		a.toString(),
		a.isEmpty(),
		Range.isEmpty(b),
		a.containsPosition(p),
		Range.containsPosition(b, p),
		Range.strictContainsPosition(a, p),
		a.containsRange(b),
		Range.containsRange(b, a),
		a.strictContainsRange(b),
		Range.strictContainsRange(b, a),
		a.plusRange(b),
		Range.plusRange(b, a),
		a.intersectRanges(b),
		Range.intersectRanges(b, a),
		a.equalsRange(right),
		Range.equalsRange(left, right),
		a.getEndPosition(),
		Range.getEndPosition(b),
		a.getStartPosition(),
		Range.getStartPosition(b),
		a.setEndPosition(line, column),
		a.setStartPosition(line, column),
		a.collapseToStart(),
		Range.collapseToStart(b),
		a.collapseToEnd(),
		Range.collapseToEnd(b),
		a.delta(delta),
		a.isSingleLine(),
		Range.fromPositions(p),
		Range.fromPositions(p, a.getStartPosition()),
		Range.lift(left),
		Range.lift(a) === a,
		Range.isIRange(left),
		Range.isIRange(p),
		Range.areIntersectingOrTouching(a, b),
		Range.areIntersecting(a, b),
		Range.areOnlyIntersecting(a, b),
		Range.compareRangesUsingStarts(a, b),
		Range.compareRangesUsingStarts(left, right),
		Range.compareRangesUsingEnds(a, b),
		Range.spansMultipleLines(a),
	];
}
