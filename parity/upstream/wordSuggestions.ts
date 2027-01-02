import { getWordAtText } from '../../upstream/src/vs/editor/common/core/wordHelper.js';
import { EditorWorker } from '../../upstream/src/vs/editor/common/services/editorWebWorker.js';
import { createTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';

interface Input {
	patterns: string[];
	setting: string | null;
	texts: { language: number; lines: string[] }[];
	steps: any[];
}

/** What `WordBasedCompletionItemProvider` and the worker of the editor do for it. */
export async function wordSuggestions(input: Input): Promise<unknown> {
	const texts = input.texts.map(({ language, lines }) => ({ language, model: createTextModel(lines.join('\n')) }));
	const open = new Set(texts);
	const result: unknown[] = [];
	for (const [kind, index, ...rest] of input.steps) {
		const text = texts[index];
		if (!open.has(text)) { continue; }
		const model = text.model;
		switch (kind) {
			case 'edit':
				model.pushEditOperations([], rest[0].map(([a, b, c, d, value]: any) => ({
					range: model.validateRange({ startLineNumber: a, startColumn: b, endLineNumber: c, endColumn: d }), text: value,
				})), () => null);
				break;
			case 'set': model.setValue(rest[0]); break;
			case 'undo': await model.undo(); break;
			case 'redo': await model.redo(); break;
			case 'close': open.delete(text); model.dispose(); break;
			case 'ask': {
				if (input.setting === 'off') { result.push(null); break; }
				const worker = new EditorWorker();
				const models = [text];
				if (input.setting !== 'currentDocument') {
					for (const other of open) {
						if (other !== text && (input.setting === 'allDocuments' || other.language === text.language)) { models.push(other); }
					}
				}
				const urls = models.map(({ model }, i) => {
					const url = `test:${i}`;
					worker.$acceptNewModel({ url, versionId: 1, lines: model.getLinesContent(), EOL: '\n' });
					return url;
				});
				const pattern = input.patterns[text.language];
				const { lineNumber, column } = model.validatePosition({ lineNumber: rest[0], column: rest[1] });
				const word = getWordAtText(column, new RegExp(pattern, 'g'), model.getLineContent(lineNumber), 0);
				const answer = await worker.$textualSuggest(urls, word?.word, pattern, 'g');
				result.push(answer!.words.sort((a, b) => a < b ? -1 : 1));
			}
		}
	}
	for (const { model } of open) { model.dispose(); }
	return result;
}
