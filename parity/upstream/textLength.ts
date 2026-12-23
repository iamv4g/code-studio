import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { OffsetRange } from '../../upstream/src/vs/editor/common/core/ranges/offsetRange.js';
import { TextLength } from '../../upstream/src/vs/editor/common/core/text/textLength.js';

const parts = ['a', 'bc', '\n', '\r\n', '\r', '😀', '\ud83d', 'é'];

interface Input {
	a: number[];
	b: number[];
	range: [number, number, number, number];
	text: number[];
	window: number[];
}

export function textLength({ a: [al, ac], b: [bl, bc], range: ends, text: indexes, window }: Input): unknown {
	const fragments = indexes.map(index => parts[index]);
	const text = fragments.join('');
	const a = new TextLength(al, ac);
	const b = new TextLength(bl, bc);
	const start = new Position(ends[0], ends[1]);
	const end = new Position(ends[2], ends[3]);
	const range = new Range(...ends);
	return [
		TextLength.zero.toString(),
		a.lineCount,
		a.columnCount,
		a.toString(),
		TextLength.lengthDiffNonNegative(a, b).toString(),
		TextLength.lengthDiffNonNegative(a, b) === TextLength.zero,
		TextLength.betweenPositions(start, end).toString(),
		TextLength.fromPosition(start).toString(),
		TextLength.ofRange(range).toString(),
		TextLength.ofText(text).toString(),
		TextLength.ofSubstr(text, new OffsetRange(window[0], window[1])).toString(),
		TextLength.sum(fragments, fragment => TextLength.ofText(fragment)).toString(),
		a.isZero(),
		a.isLessThan(b),
		a.isGreaterThan(b),
		a.isGreaterThanOrEqualTo(b),
		a.equals(b),
		a.compare(b),
		a.add(b).toString(),
		a.createRange(start).toString(),
		a.toRange().toString(),
		a.toLineRange().toString(),
		a.addToPosition(start).toString(),
		a.addToRange(range).toString(),
	];
}
