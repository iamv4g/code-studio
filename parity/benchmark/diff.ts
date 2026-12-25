import { createDiffComputer } from '@vscode/diff';
import { DefaultLinesDiffComputer } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/defaultLinesDiffComputer.js';
import { ExternalLinesDiffComputer } from '../../upstream/src/vs/editor/common/diff/externalLinesDiffComputer.js';
import { LegacyLinesDiffComputer } from '../../upstream/src/vs/editor/common/diff/legacyLinesDiffComputer.js';
import { ILinesDiffComputer } from '../../upstream/src/vs/editor/common/diff/linesDiffComputer.js';
import { check, keep, measure } from './measure.js';

let seed = 7;
const below = (max: number) => (seed = seed * 48271 % 2147483647) % max;
const words = 'final value = compute(range, offset); return the lines that changed between two versions of a file'.split(' ');
const vietnamese = 'Tôi muốn trình soạn thảo chạy thật nhanh với tiếng Việt có dấu và những dòng rất dài'.split(' ');
const line = (from: string[], length: number) => '  '.repeat(below(4)) + Array.from({ length }, () => from[below(from.length)]).join(' ');
const text = (length: number, from = words) => Array.from({ length }, () => line(from, 8));
const changeWord = (line: string) => {
	const words = line.split(' ');
	words[below(words.length)] = 'changed';
	return words.join(' ');
};
const edit = (lines: string[], perThousand: number, from = words) => lines.flatMap(old => {
	const n = below(1000);
	if (n >= perThousand) { return [old]; }
	switch (n % 4) {
		case 0: return [];
		case 1: return [old, line(from, 8)];
		case 2: return [line(from, 8)];
		default: return [changeWord(old)];
	}
});

/** What VS Code uses: `advanced` is the setting, `default` is the wasm of the package. */
const computers: [string, ILinesDiffComputer][] = [
	['advanced', new DefaultLinesDiffComputer()],
	['default', new ExternalLinesDiffComputer(await createDiffComputer({ useWasm: true }))],
	['legacy', new LegacyLinesDiffComputer()],
];
function measureDiff(name: string, original: string[], modified: string[], computeMoves = false, ignoreTrimWhitespace = true): void {
	for (const [algorithm, computer] of computers) {
		const compute = () => computer.computeDiff(original, modified, { ignoreTrimWhitespace, maxComputationTimeMs: 0, computeMoves });
		const { changes, moves } = compute();
		check(`${algorithm}: ${name}`, `${changes.length} ${changes[0]} ${changes[changes.length - 1]} ${moves.length}`);
		measure(`${algorithm}: ${name}`, 1, () => keep(compute().changes.length));
	}
}

for (const lineCount of [100, 1000, 10000]) {
	const lines = text(lineCount);
	measureDiff(`${lineCount} lines, 1% changed`, lines, edit(lines, 10));
	measureDiff(`${lineCount} lines, 20% changed`, lines, edit(lines, 200));
}
const large = text(50000);
measureDiff('50000 lines, 1% changed', large, edit(large, 10));
const vietnameseLines = text(1000, vietnamese);
measureDiff('1000 Vietnamese lines, 5% changed', vietnameseLines, edit(vietnameseLines, 50, vietnamese));
const longLine = line(words, 2000).split(' ');
const changedLine = [...longLine];
for (let i = 0; i < 40; i++) { changedLine[below(longLine.length)] = 'changed'; }
measureDiff('a line of 13000 characters, 40 words changed', [longLine.join(' ')], [changedLine.join(' ')]);
measureDiff('300 lines, all different', text(300), text(300));
const lines = text(5000);
measureDiff('5000 lines, 400 moved', lines, [...lines.slice(500, 900), ...lines.slice(0, 500), ...lines.slice(900)], true);
measureDiff('5000 lines, all indented', lines, lines.map(line => `  ${line}`), false, false);
