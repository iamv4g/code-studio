// Runs the original TypeScript. Usage: node upstream.mjs <cases.json> <results.json>
import { readFileSync, writeFileSync } from 'node:fs';
import { position } from './position.js';
import { range } from './range.js';

const scenarios: Record<string, (input: any) => unknown> = { position, range };

const [casesPath, resultsPath] = process.argv.slice(2);
const cases: Record<string, unknown[]> = JSON.parse(readFileSync(casesPath, 'utf8'));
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
writeFileSync(resultsPath, JSON.stringify(results));
