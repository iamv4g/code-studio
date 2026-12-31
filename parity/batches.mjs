// The JavaScript side of `lib/batches.dart`: one batch in each line.
import { fork } from 'node:child_process';
import { closeSync, openSync, readSync, writeFileSync } from 'node:fs';
import { availableParallelism } from 'node:os';

/**
 * Writes `run(line)`, or what it promises, for each line of the file with inputs.
 *
 * As many processes as the machine has processors run the lines. Each is the program
 * that calls this, started once more, so `run` must not depend on the lines before.
 * The results stand in the order of the lines. Threads would have a stack of another
 * size, and a deep recursion could end elsewhere.
 */
export async function runBatches(casesPath, resultsPath, run) {
	if (process.send) {
		process.on('message', async line => process.send(await run(line)));
		return;
	}
	const helpers = Array.from({ length: availableParallelism() }, () =>
		fork(process.argv[1], process.argv.slice(2), { serialization: 'advanced' }));
	let isDone = false;
	for (const helper of helpers) {
		helper.on('exit', (code, signal) => {
			if (isDone && code === 0) {
				return;
			}
			console.error(`A process that ran batches ended with ${signal ?? code}.`);
			// One that is in a loop would keep the output open, for which the caller waits.
			for (const other of helpers) {
				other.kill('SIGKILL');
			}
			process.exit(1);
		});
	}
	const results = openSync(resultsPath, 'w');
	try {
		const free = [...helpers];
		let onFree;
		// What the first lines not written yet promise, in their order.
		const promised = [];
		for (const line of readLines(casesPath)) {
			// Not more, because they are in memory while the first of them takes long.
			if (promised.length === 2 * helpers.length) {
				writeFileSync(results, `${await promised.shift()}\n`);
			}
			if (free.length === 0) {
				await new Promise(resolve => onFree = resolve);
			}
			const helper = free.pop();
			promised.push(new Promise(resolve => {
				helper.once('message', result => {
					free.push(helper);
					onFree?.();
					resolve(result);
				});
				helper.send(line);
			}));
		}
		for (const result of promised) {
			writeFileSync(results, `${await result}\n`);
		}
	} finally {
		closeSync(results);
	}
	// Then they end by themselves, after what the last lines may have left to do.
	isDone = true;
	for (const helper of helpers) {
		helper.disconnect();
	}
}

/**
 * The lines of a file, which each end with a line feed.
 *
 * In pieces, because Node reads no file of more than 2 GiB at once. As bytes,
 * because a piece may end within a character. Not with `readline`, which also
 * ends a line at U+2028, which JSON allows inside a string.
 */
function* readLines(path) {
	const file = openSync(path, 'r');
	try {
		// The parts of a line that goes over the end of a piece.
		let parts = [];
		while (true) {
			const piece = Buffer.allocUnsafe(1 << 20);
			const length = readSync(file, piece, 0, piece.length, null);
			if (length === 0) {
				return;
			}
			const bytes = piece.subarray(0, length);
			let start = 0;
			for (let end; (end = bytes.indexOf(10, start)) !== -1; start = end + 1) {
				parts.push(bytes.subarray(start, end));
				yield Buffer.concat(parts).toString('utf8');
				parts = [];
			}
			parts.push(bytes.subarray(start));
		}
	} finally {
		closeSync(file);
	}
}
