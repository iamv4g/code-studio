/** The part of the names to which `benchmark.dart` limits the operations. */
declare const only: string;

/** Whether some operation of `part` can be wanted, whose names start with it and a colon. A program asks before it prepares a large file. */
export const isWanted = (part: string) => !only.includes(':') || part.endsWith(only.split(':')[0]);

/** Does the same as `measure.dart`. */
export function measure(name: string, operations: number, body: (i: number) => void): void {
	if (!name.includes(only)) {
		return;
	}
	const start = performance.now();
	let i = 0;
	while (performance.now() - start < 420) {
		body(i++);
	}
	const runs = Math.ceil(i / 14);
	const rounds: number[] = [];
	const total = performance.now();
	while (rounds.length < 15 && (rounds.length < 3 || performance.now() - total < 3000)) {
		const start = performance.now();
		for (let run = 0; run < runs; run++) {
			body(i++);
		}
		rounds.push((performance.now() - start) * 1e6 / runs);
	}
	rounds.sort((a, b) => a - b);
	console.log(`${name}, ns\t${(rounds[rounds.length >> 1] / operations).toFixed(1)}`);
}

/** Prints what the work gave. It has to be the same for the port and upstream. */
export function check(name: string, result: unknown): void {
	console.log(`check ${name}\t${result}`);
}

/** Uses `result`, so that no compiler leaves the work out. */
export function keep(result: number): void {
	if (result === -42) {
		console.log(result);
	}
}
