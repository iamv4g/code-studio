import { binarySearch2, CallbackIterable } from '../../upstream/src/vs/base/common/arrays.js';

export function arrays(input: { items: number[]; key: number; divisor: number }): unknown {
	const { items, key, divisor } = input;
	const sorted = [...items].sort((a, b) => a - b);

	const log: number[] = [];
	const iterable = new CallbackIterable<[number, number]>(callback => {
		for (let index = 0; index < items.length; index++) {
			log.push(index);
			if (!callback([items[index], index])) {
				break;
			}
		}
	});
	const some = iterable.filter(item => item[0] % divisor === 0);
	const taken: number[] = [];
	some.map(item => item[0]).iterate(item => {
		taken.push(item);
		return item < key;
	});
	return [
		binarySearch2(sorted.length, index => sorted[index] - key),
		taken,
		iterable.map(item => item[0] * 2).toArray(),
		some.toArray(),
		some.findLast(item => item[0] < key) ?? null,
		some.findLastMaxBy((a, b) => a[0] - b[0]) ?? null,
		CallbackIterable.empty.toArray(),
		log,
	];
}
