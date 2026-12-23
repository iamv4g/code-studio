/** Does the same as `measure.dart`. */
export function measure(name: string, operations: number, body: (i: number) => void): void {
	const start = performance.now();
	let i = 0;
	while (performance.now() - start < 1000) {
		body(i++);
	}
	const runs = Math.ceil(i / 10);
	const rounds: number[] = [];
	for (let round = 0; round < 15; round++) {
		const start = performance.now();
		for (let run = 0; run < runs; run++) {
			body(i++);
		}
		rounds.push((performance.now() - start) * 1e6 / runs);
	}
	rounds.sort((a, b) => a - b);
	console.log(`${name}, ns\t${(rounds[7] / operations).toFixed(1)}`);
}
