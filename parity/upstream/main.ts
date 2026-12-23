// Runs the original TypeScript. Usage: node upstream.mjs <cases.jsonl> <results.jsonl>
import { runBatches } from '../batches.mjs';
import { characterClassifier } from './characterClassifier.js';
import { charCode } from './charCode.js';
import { columnRange } from './columnRange.js';
import { editOperation } from './editOperation.js';
import { eolCounter } from './eolCounter.js';
import { errors } from './errors.js';
import { offsetRange } from './offsetRange.js';
import { position } from './position.js';
import { range } from './range.js';
import { rgba } from './rgba.js';
import { selection } from './selection.js';
import { uint } from './uint.js';

const scenarios: Record<string, (input: any) => unknown> = {
	characterClassifier,
	charCode,
	columnRange,
	editOperation,
	eolCounter,
	errors,
	offsetRange,
	position,
	range,
	rgba,
	selection,
	uint,
};

const [casesPath, resultsPath] = process.argv.slice(2);
runBatches(casesPath, resultsPath, (line: string) => {
	const cases: Record<string, unknown[]> = JSON.parse(line);
	const results: Record<string, unknown[]> = {};
	for (const [name, inputs] of Object.entries(cases)) {
		const run = scenarios[name];
		if (!run) {
			throw new Error(`No upstream scenario "${name}"`);
		}
		results[name] = inputs.map(input => {
			try {
				return run(input) ?? null;
			} catch {
				return { threw: true };
			}
		});
	}
	return JSON.stringify(results);
});
