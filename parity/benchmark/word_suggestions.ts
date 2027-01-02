import { DEFAULT_WORD_REGEXP } from '../../upstream/src/vs/editor/common/core/wordHelper.js';
import { EditorWorker } from '../../upstream/src/vs/editor/common/services/editorWebWorker.js';
import { createTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';
import { isWanted, keep } from './measure.js';

const median = async (name: string, run: (i: number) => Promise<number>) => {
	if (!isWanted(name)) { return; }
	const times: number[] = [];
	for (let i = 0; i < 9; i++) { times.push(await run(i)); }
	times.sort((a, b) => a - b);
	console.log(`${name}, ns\t${times[4] * 1e6}`);
};

for (const [kind, different] of [['many words', 1000003], ['few words', 50]] as const) {
	for (const count of [1000, 100000]) {
		const lines = Array.from({ length: count }, (_, i) => `  final name${i * 7919 % different} = call(value${i * 31 % different}, 'text', ${i});`);
		const ask = async (worker: EditorWorker, wordAtCursor: string) =>
			keep((await worker.$textualSuggest(['test:a'], wordAtCursor, DEFAULT_WORD_REGEXP.source, DEFAULT_WORD_REGEXP.flags))!.words.length);
		await median(`${count} lines, ${kind}: the first list`, async () => {
			const model = createTextModel(lines.join('\n'));
			const start = performance.now();
			const worker = new EditorWorker();
			worker.$acceptNewModel({ url: 'test:a', versionId: 1, lines: model.getLinesContent(), EOL: '\n' });
			await ask(worker, 'name');
			const time = performance.now() - start;
			model.dispose();
			return time;
		});
		const worker = new EditorWorker();
		worker.$acceptNewModel({ url: 'test:a', versionId: 1, lines: [...lines], EOL: '\n' });
		await ask(worker, 'name');
		await median(`${count} lines, ${kind}: a list after a letter`, async i => {
			const start = performance.now();
			worker.$acceptModelChanged('test:a', {
				changes: [{ range: { startLineNumber: 500, startColumn: 1, endLineNumber: 500, endColumn: 1 }, rangeOffset: 0, rangeLength: 0, text: 'x' }],
				eol: '\n', versionId: i + 2, isUndoing: false, isRedoing: false,
			} as any);
			await ask(worker, 'name');
			return performance.now() - start;
		});
	}
}
