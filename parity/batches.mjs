// The JavaScript side of `lib/batches.dart`: one batch in each line.
import { closeSync, openSync, readFileSync, writeFileSync } from 'node:fs';

/** Writes `run(line)` for each line of the file with inputs. */
export function runBatches(casesPath, resultsPath, run) {
	// Bytes, because the whole file may not fit in a string. `readline` also
	// ends a line at U+2028, which JSON allows inside a string.
	const cases = readFileSync(casesPath);
	const results = openSync(resultsPath, 'w');
	try {
		let start = 0;
		for (let end; (end = cases.indexOf(10, start)) !== -1; start = end + 1) {
			writeFileSync(results, `${run(cases.toString('utf8', start, end))}\n`);
		}
	} finally {
		closeSync(results);
	}
}
