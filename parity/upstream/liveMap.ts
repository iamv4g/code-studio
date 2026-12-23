export function liveMap({ keys, operations }: { keys: number[]; operations: number[][][] }): unknown {
	const log: unknown[] = [];
	let value = 0;
	const map = new Map<number, number>();
	for (const key of keys) {
		map.set(key, value++);
	}
	let step = 0;
	for (const entry of map) {
		log.push([entry[0], entry[1]]);
		if (step === operations.length) {
			break;
		}
		for (const [action, key] of operations[step++]) {
			if (action < 3) {
				log.push(map.get(key) ?? null);
				map.delete(key);
			} else if (action < 7) {
				map.set(key, value++);
			} else if (key < 2) {
				map.clear();
			}
			log.push([map.size, map.has(key), ...map.keys(), ...map.values()]);
		}
	}
	return log;
}
