export function liveSet({ size, operations }: { size: number; operations: number[][] }): unknown {
	const log: unknown[] = [];
	const set = new Set<number>();
	for (let i = 0; i < size; i++) {
		set.add(i);
	}
	const iterators = [set.values(), set.values()];
	for (const [action, start, count] of operations) {
		const elements = Array.from({ length: count }, (_, i) => start + i);
		if (action < 5) {
			log.push(elements.map(element => set.delete(element)));
		} else if (action < 8) {
			log.push(elements.map(element => set.has(element)));
		} else if (action < 11) {
			elements.forEach(element => set.add(element));
		} else if (action < 15) {
			for (const _ of elements) {
				const { done, value } = iterators[start % 2].next();
				if (done) {
					iterators[start % 2] = set.values();
					break;
				}
				log.push(value);
			}
		} else if (start < 9) {
			set.clear();
		}
		log.push([set.size, ...set]);
	}
	return log;
}
