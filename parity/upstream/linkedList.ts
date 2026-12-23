import { LinkedList } from '../../upstream/src/vs/base/common/linkedList.js';

export function linkedList(operations: [number, number][]): unknown {
	const list = new LinkedList<number>();
	const log: unknown[] = [];
	const removers = new Map<number, () => void>();
	const mark = new LinkedList<number>()['_first'];
	let next = 0;

	const apply = (action: number, i: number) => {
		mark.next = mark.prev = mark;
		switch (action) {
			case 0: case 1: case 2:
				removers.set(next, list.push(next));
				next++;
				break;
			case 3: case 4:
				removers.set(next, list.unshift(next));
				next++;
				break;
			case 5: case 6: case 7:
				removers.get(i)?.();
				break;
			case 8:
				log.push(list.shift() ?? null);
				break;
			case 9:
				log.push(list.pop() ?? null);
				break;
			case 10:
				log.push(list.peek() ?? null);
				break;
			default:
				if (i < 3) {
					list.clear();
				}
		}
		log.push([list.size, list.isEmpty(), ...list]);
	};

	const half = Math.floor(operations.length / 2);
	for (const [action, i] of operations.slice(0, half)) {
		apply(action, i);
	}
	const rest = operations.slice(half);
	for (const element of list) {
		log.push(element);
		if (!rest.length) {
			break;
		}
		const [action, i] = rest.shift()!;
		apply(action, i);
	}
	return log;
}
