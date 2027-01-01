import '../upstream/browserStandIns.js';
import { EditorOptions } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { LanguageFeatureRegistry } from '../../upstream/src/vs/editor/common/languageFeatureRegistry.js';
import { CompletionItemKind, CompletionItemProvider } from '../../upstream/src/vs/editor/common/languages.js';
import { CompletionModel } from '../../upstream/src/vs/editor/contrib/suggest/browser/completionModel.js';
import { CompletionItem, CompletionOptions, provideSuggestionItems, SnippetSortOrder } from '../../upstream/src/vs/editor/contrib/suggest/browser/suggest.js';
import { WordDistance } from '../../upstream/src/vs/editor/contrib/suggest/browser/wordDistance.js';
import { createTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';
import { check, isWanted, keep, measure } from './measure.js';

const parts = [
	'get', 'set', 'model', 'editor', 'line', 'on', 'did', 'change', 'text', 'view',
	'cursor', 'state', 'is', 'to', 'string', 'create', 'number', 'x', 'range', 'id',
];

const wordOf = (i: number) => {
	let result = '';
	let rest = (i * 7919 + 13) % 1000003;
	for (let n = 0; n < 2 + i % 4; n++) {
		const part = parts[rest % 20];
		result += n === 0 ? part : part[0].toUpperCase() + part.substring(1);
		rest = Math.floor(rest / 20) + i % 17;
	}
	return `${result}${i % 100}`;
};

for (const count of [1000, 10000, 100000]) {
	const range = { startLineNumber: 1, startColumn: 1, endLineNumber: 1, endColumn: 1 };
	const suggestions = Array.from({ length: count }, (_, i) => {
		const word = wordOf(i);
		return { label: word, kind: i % 9 === 0 ? CompletionItemKind.Snippet : CompletionItemKind.Method, insertText: word, range, sortText: word };
	});
	const newItems = () => {
		const list = { suggestions };
		const provider: any = { provideCompletionItems: () => undefined };
		const position = { lineNumber: 1, column: 1 };
		return suggestions.map(item => new CompletionItem(position, item, list, provider));
	};
	if (isWanted(`${count} items: ask a provider and sort`)) {
		const registry = new LanguageFeatureRegistry<CompletionItemProvider>();
		registry.register('*', { _debugDisplayName: 'test', provideCompletionItems: () => ({ suggestions }) });
		const text = createTextModel('word');
		const times: number[] = [];
		for (let i = 0; i < 7; i++) {
			const start = performance.now();
			const result = await provideSuggestionItems(registry, text, new Position(1, 1), new CompletionOptions(SnippetSortOrder.Inline));
			times.push(performance.now() - start);
			keep(result.items.length);
		}
		times.sort((a, b) => a - b);
		console.log(`${count} items: ask a provider and sort, ns\t${times[3] * 1e6}`);
	}

	const items = newItems();
	const newModel = () => new CompletionModel(items, 1, { leadingLineContent: '', characterCountDelta: 0 }, WordDistance.None, EditorOptions.suggest.defaultValue, 'inline');
	const row = (name: string, operations: number, run: () => number) => {
		measure(`${count} items: ${name}`, operations, () => keep(run()));
		check(`${count} items: ${name}`, run());
	};

	row('make them', 1, () => newItems().length);
	row('show all', 1, () => newModel().items.length);
	const model = newModel();
	const type = (word: string) => {
		let result = 0;
		for (let i = 0; i <= word.length; i++) {
			model.lineContext = { leadingLineContent: word.substring(0, i), characterCountDelta: i };
			result += model.items.length + (model.items[0]?.score[0] ?? 0);
		}
		return result;
	};
	for (const word of ['s', 'set', 'getmodel', 'onDidChange', 'zzz']) {
		row(`type ${word}, each letter`, word.length + 1, () => type(word));
	}
	row('the letters set at once', 1, () => {
		const other = newModel();
		other.lineContext = { leadingLineContent: 'set', characterCountDelta: 3 };
		return other.items.length + other.items[0].score[0];
	});
}
