import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { ISerializedLineRange, LineRange, LineRangeSet } from '../../upstream/src/vs/editor/common/core/ranges/lineRange.js';
import { attempt } from './attempt.js';

interface Input {
	a: number[];
	b: number[];
	ends: number[];
	value: number;
	margins: number[];
	range: [number, number, number, number];
	ranges: ISerializedLineRange[];
	others: ISerializedLineRange[];
	lists: ISerializedLineRange[][];
	window: number[];
}

export function lineRange(input: Input): unknown {
	const { a: [a0, a1], b: [b0, b1], ends: [e0, e1], value, margins: [m0, m1] } = input;
	const a = new LineRange(a0, a1);
	const b = new LineRange(b0, b1);
	const range = new Range(...input.range);
	const ranges = input.ranges.map(LineRange.deserialize);
	return [
		a.startLineNumber,
		a.endLineNumberExclusive,
		a.toString(),
		a.serialize(),
		a.isEmpty,
		a.length,
		a.equals(b),
		a.equals(new LineRange(a0, a1)),
		attempt(() => new LineRange(e0, e1).toString()),
		attempt(() => LineRange.ofLength(value, m0).toString()),
		LineRange.fromRange(range).toString(),
		LineRange.fromRangeInclusive(range).toString(),
		LineRange.compareByStart(a, b),
		strings(LineRange.subtract(a, b)),
		strings(LineRange.subtract(b, a)),
		LineRange.subtract(a, undefined)[0] === a,
		attempt(() => LineRange.join(ranges).toString()),
		strings(LineRange.joinMany(input.lists.map(list => list.map(LineRange.deserialize)))),
		a.contains(value),
		a.containsRange(b),
		a.delta(m0).toString(),
		attempt(() => a.deltaLength(m0).toString()),
		a.join(b).toString(),
		a.intersect(b)?.toString() ?? null,
		a.intersectsStrict(b),
		a.intersectsOrTouches(b),
		a.toInclusiveRange()?.toString() ?? null,
		a.toExclusiveRange().toString(),
		...(a.length < 100 ? [
			a.mapToLineArray(lineNumber => lineNumber * 2),
			(() => {
				const seen: number[] = [];
				a.forEach(lineNumber => seen.push(lineNumber));
				return seen;
			})(),
		] : []),
		a.toOffsetRange().toString(),
		a.distanceToRange(b),
		a.distanceToLine(value),
		attempt(() => a.addMargin(m0, m1).toString()),
		runSet(ranges, input.others.map(LineRange.deserialize), input.window, value, m0),
	];
}

function runSet(ranges: LineRange[], others: LineRange[], window: number[], value: number, delta: number): unknown {
	const set = new LineRangeSet();
	const steps: unknown[] = [];
	for (const range of ranges) {
		set.addRange(range);
		steps.push([strings(set.ranges), set.ranges.map(other => other === range)]);
	}
	const other = new LineRangeSet();
	others.forEach(range => other.addRange(range));
	const range = new LineRange(window[0], window[1]);
	const union = set.getUnion(other);
	return [
		steps,
		set.toString(),
		set.ranges === set.ranges,
		Array.from({ length: 30 }, (_, line) => set.contains(line)),
		set.contains(value),
		set.intersects(range),
		union.toString(),
		union === set,
		union === other,
		set.subtractFrom(range).toString(),
		set.getIntersection(other).toString(),
		other.getIntersection(set).toString(),
		set.getWithDelta(delta).toString(),
	];
}

function strings(ranges: readonly LineRange[]): string[] {
	return ranges.map(range => range.toString());
}
