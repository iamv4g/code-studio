import { OffsetRange, OffsetRangeSet } from '../../upstream/src/vs/editor/common/core/ranges/offsetRange.js';
import { attempt } from './attempt.js';

interface Input {
	a: number[];
	b: number[];
	ends: number[];
	value: number;
	margins: number[];
	items: number[];
	ranges: number[][];
	window: number[];
}

export function offsetRange({ a: [a0, a1], b: [b0, b1], ends: [e0, e1], value, margins: [m0, m1], items, ranges, window }: Input): unknown {
	const text = items.join('');
	const a = new OffsetRange(a0, a1);
	const b = new OffsetRange(b0, b1);
	return [
		a,
		a.toString(),
		a.isEmpty,
		a.length,
		a.equals(b),
		OffsetRange.equals(a, OffsetRange.fromTo(a0, a1)),
		attempt(() => new OffsetRange(e0, e1)),
		OffsetRange.tryCreate(e0, e1),
		attempt(() => OffsetRange.ofLength(value)),
		attempt(() => OffsetRange.ofStartAndLength(value, m0)),
		OffsetRange.emptyAt(value),
		a.delta(m0),
		attempt(() => a.deltaStart(m0)),
		attempt(() => a.deltaEnd(m0)),
		a.containsRange(b),
		a.contains(value),
		a.join(b),
		a.intersect(b),
		a.intersectionLength(b),
		a.intersects(b),
		a.intersectsOrTouches(b),
		a.isBefore(b),
		a.isAfter(b),
		a.slice(items),
		a.slice(items) === items,
		a.substring(text),
		attempt(() => a.clip(value)),
		attempt(() => a.clipCyclic(value)),
		...(a.length < 100 ? [
			a.map(offset => offset * 2),
			(() => {
				const seen: number[] = [];
				a.forEach(offset => seen.push(offset));
				return seen;
			})(),
		] : []),
		attempt(() => a.joinRightTouching(b)),
		attempt(() => a.withMargin(m0)),
		attempt(() => a.withMargin(m0, m1)),
		runSet(ranges, window),
	];
}

function runSet(ranges: number[][], window: number[]): unknown {
	const set = new OffsetRangeSet();
	const list: OffsetRange[] = [];
	const steps: unknown[] = [];
	for (const [start, end] of ranges) {
		const range = new OffsetRange(start, end);
		set.addRange(range);
		OffsetRange.addRange(range, list);
		steps.push([set.ranges, [...list], list.map(other => other === range)]);
	}
	const other = new OffsetRange(window[0], window[1]);
	return [
		steps,
		set.toString(),
		set.length,
		set.intersectsStrict(other),
		set.intersectWithRange(other).toString(),
		set.intersectWithRangeLength(other),
		set.ranges === set.ranges,
	];
}
