import { LineRange } from '../../upstream/src/vs/editor/common/core/ranges/lineRange.js';
import { OffsetRange } from '../../upstream/src/vs/editor/common/core/ranges/offsetRange.js';
import { DiffAlgorithmResult, InfiniteTimeout, ITimeout, OffsetPair, SequenceDiff } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/algorithms/diffAlgorithm.js';
import { DynamicProgrammingDiffing } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/algorithms/dynamicProgrammingDiffing.js';
import { MyersDiffAlgorithm } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/algorithms/myersDiffAlgorithm.js';
import { LineSequence } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/lineSequence.js';
import { isSpace, LineRangeFragment } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/utils.js';
import { DetailedLineRangeMapping } from '../../upstream/src/vs/editor/common/diff/rangeMapping.js';
import { attempt } from './attempt.js';

// The one of upstream; sequenceOptimizations.ts puts another in its place.
const { equals } = OffsetPair.prototype;

type Four = [number, number, number, number];

interface Input {
	first: string[];
	second: string[];
	weights: number[];
	timesOut: boolean;
	diffs: [Four, Four];
	offset: number;
	range: [number, number];
}

export function diffAlgorithms({ first, second, weights, timesOut, diffs, offset, range }: Input): unknown {
	const timeout: ITimeout = timesOut ? { isValid: () => false } : InfiniteTimeout.instance;
	const hashes = new Map<string, number>();
	const sequence = (lines: string[]) => new LineSequence(lines.map(line => {
		const text = line.trim();
		if (!hashes.has(text)) {
			hashes.set(text, hashes.size);
		}
		return hashes.get(text)!;
	}), lines);
	const sequence1 = sequence(first);
	const sequence2 = sequence(second);

	const dynamicProgramming = new DynamicProgrammingDiffing();
	const myers = withLargeArrays(() => new MyersDiffAlgorithm().compute(sequence1, sequence2, timeout));
	const [diff1, diff2] = diffs.map(([a, b, c, d]) => new SequenceDiff(new OffsetRange(a, b), new OffsetRange(c, d)));
	return [
		result(myers),
		result(dynamicProgramming.compute(sequence1, sequence2, timeout)),
		result(dynamicProgramming.compute(sequence1, sequence2, timeout, (offset1, offset2) => first[offset1] === second[offset2]
			? first[offset1].length === 0 ? 0.1 : weights[first[offset1].length % 4] / 4
			: 0.99)),
		SequenceDiff.invert(myers.diffs, first.length).join(' '),
		...Array.from({ length: first.length + 1 }, (_, i) => sequence1.getBoundaryScore(i)),
		...Array.from({ length: Math.min(first.length, second.length) }, (_, i) => sequence1.isStronglyEqual(i, first.length - 1 - i)),
		...Array.from({ length: 8 }, (_, count) => sequence1.getText(new OffsetRange(range[0], Math.max(range[0], range[1]))).replace(/\s/g, '').length > count),
		`${diff1}`,
		`${diff1.swap()}`,
		`${diff1.join(diff2)}`,
		`${diff1.intersect(diff2) ?? null}`,
		...[offset, -offset].flatMap(offset => [
			`${diff1.delta(offset)}`,
			attempt(() => `${diff1.deltaStart(offset)}`),
			attempt(() => `${diff1.deltaEnd(offset)}`),
			`${diff1.getStarts().delta(offset)}`,
		]),
		diff1.delta(offset) === diff1,
		diff1.deltaStart(0) === diff1,
		diff1.deltaEnd(0) === diff1,
		`${diff1.getEndExclusives()}`,
		equals.call(diff1.getStarts(), diff2.getStarts()),
		`${OffsetPair.zero} ${OffsetPair.max}`,
		...(first.length > 0 && second.length > 0 ? [(() => {
			const range1 = new LineRange(1, first.length + 1);
			const range2 = new LineRange(Math.floor(second.length / 2) + 1, second.length + 1);
			const source = new DetailedLineRangeMapping(range1, range2, undefined);
			const fragment = new LineRangeFragment(range1, first, source);
			const other = new LineRangeFragment(range2, second, source);
			return [
				`${fragment.computeSimilarity(other)}`,
				`${other.computeSimilarity(fragment)}`,
				`${fragment.range}`,
				fragment.source === source,
			];
		})()] : []),
		[32, 9, 10, 160].map(isSpace),
	];
}

function result({ diffs, hitTimeout }: DiffAlgorithmResult): unknown {
	return [diffs.join(' '), hitTimeout];
}

/**
 * Upstream reads after the end of an array that did not grow yet and then misses equal elements,
 * see port/notes/diff.md. With arrays that are large from the start it finds what the port finds.
 */
export function withLargeArrays<T>(body: () => T): T {
	const original = globalThis.Int32Array;
	globalThis.Int32Array = class extends original {
		constructor(length: number) { super(Math.max(length, 20000)); }
	} as unknown as Int32ArrayConstructor;
	try {
		return body();
	} finally {
		globalThis.Int32Array = original;
	}
}
