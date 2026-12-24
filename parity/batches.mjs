// The JavaScript side of `lib/batches.dart`: one batch in each line.
import { closeSync, openSync, readSync, writeFileSync } from 'node:fs';

/** Writes `run(line)`, or what it promises, for each line of the file with inputs. */
export async function runBatches(casesPath, resultsPath, run) {
	const results = openSync(resultsPath, 'w');
	try {
		for (const line of readLines(casesPath)) {
			writeFileSync(results, `${await run(line)}\n`);
		}
	} finally {
		closeSync(results);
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
