import { findFirstIdxMonotonousOrArrLen, findFirstMax, findFirstMin, findFirstMonotonous, findLastIdxMonotonous, findLastMax, findLastMonotonous, findMaxIdx, MonotonousArray } from '../../upstream/src/vs/base/common/arraysFind.js';

interface Input {
	items: number[];
	limit: number;
	window: number[];
	limits: number[];
	checked: boolean;
}

export function arraysFind({ items, limit, window: [start, end], limits, checked }: Input): unknown {
	const sorted = [...items].sort((a, b) => a - b);
	const pairs = items.map((value, index) => [value, index]);
	const compare = (a: number[], b: number[]) => a[0] - b[0];
	return [
		findLastMonotonous(sorted, n => n <= limit) ?? null,
		findLastIdxMonotonous(sorted, n => n <= limit),
		findLastIdxMonotonous(sorted, n => n <= limit, start, end),
		findFirstMonotonous(sorted, n => n >= limit) ?? null,
		findFirstIdxMonotonousOrArrLen(sorted, n => n >= limit),
		findFirstIdxMonotonousOrArrLen(sorted, n => n >= limit, start, end),
		findFirstMax(pairs, compare) ?? null,
		findLastMax(pairs, compare) ?? null,
		findFirstMin(pairs, compare) ?? null,
		findMaxIdx(pairs, compare),
		runMonotonous(sorted, limits, checked),
	];
}

function runMonotonous(sorted: number[], limits: number[], checked: boolean): unknown[] {
	const array = new MonotonousArray(sorted);
	MonotonousArray.assertInvariants = checked;
	try {
		return limits.map(limit => {
			try {
				return array.findLastMonotonous(n => n <= limit) ?? null;
			} catch (error) {
				return { error: (error as Error).message };
			}
		});
	} finally {
		MonotonousArray.assertInvariants = false;
	}
}
