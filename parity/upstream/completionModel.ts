import { createMatches } from '../../upstream/src/vs/base/common/filters.js';
import { EditorOptions } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { CompletionModel } from '../../upstream/src/vs/editor/contrib/suggest/browser/completionModel.js';
import { CompletionItem, getSuggestionComparator, SnippetSortOrder } from '../../upstream/src/vs/editor/contrib/suggest/browser/suggest.js';
import { LRUMemory, NoMemory, PrefixMemory } from '../../upstream/src/vs/editor/contrib/suggest/browser/suggestMemory.js';
import { WordDistance } from '../../upstream/src/vs/editor/contrib/suggest/browser/wordDistance.js';
import { createTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';

interface Item {
	label: string; kind: number; provider: number; start: number; replace: number; hasInsert: boolean;
	line: number; sortText?: string; filterText?: string; preselect?: boolean; insertText?: string;
	askedAt?: number;
}

interface Input {
	line: string; items: Item[]; copies: number; incomplete: number; snippets: 'top' | 'bottom' | 'inline' | 'none';
	filterGraceful: boolean; matchOnWordStartOnly: boolean; hasDistance: boolean;
	mode: 'first' | 'recentlyUsed' | 'recentlyUsedByPrefix';
	steps: { typed: string; isSkipped?: boolean; take?: number }[];
}

export function completionModel(input: Input): unknown {
	const { line, snippets } = input;
	const position = { lineNumber: 1, column: line.length + 1 };
	const providers: any[] = [0, 1, 2].map(() => ({ provideCompletionItems: () => undefined }));
	const lists = providers.map((_, i) => ({ suggestions: [], incomplete: i === input.incomplete }));
	const items: CompletionItem[] = [];
	for (let copy = input.copies; copy > 0; copy--) {
		for (const item of input.items) {
			const range = { startLineNumber: item.line, startColumn: item.start, endLineNumber: item.line, endColumn: item.replace };
			items.push(new CompletionItem({ ...position, column: item.askedAt ?? position.column }, {
				label: item.label,
				kind: item.kind,
				insertText: item.insertText ?? item.label,
				// As provideSuggestionItems does
				sortText: item.sortText || item.label,
				filterText: item.filterText,
				preselect: item.preselect,
				range: item.hasInsert ? { insert: { ...range, endColumn: position.column }, replace: range } : range,
			}, lists[item.provider], providers[item.provider]));
		}
	}
	const indices = new Map(items.map((item, i) => [item, i]));
	const order = { top: SnippetSortOrder.Top, bottom: SnippetSortOrder.Bottom, inline: SnippetSortOrder.Inline, none: SnippetSortOrder.Inline };
	items.sort(getSuggestionComparator(order[snippets]));
	const distance = input.hasDistance ? new class extends WordDistance {
		distance(_: unknown, item: any) { return item.label.length % 3; }
	} : WordDistance.None;
	const model = new CompletionModel(items, position.column, { leadingLineContent: line, characterCountDelta: 0 }, distance, {
		...EditorOptions.suggest.defaultValue,
		filterGraceful: input.filterGraceful,
	}, snippets, { firstMatchCanBeWeak: !input.matchOnWordStartOnly, boostFullMatch: true });
	const memory = new { first: NoMemory, recentlyUsed: LRUMemory, recentlyUsedByPrefix: PrefixMemory }[input.mode]();

	const describe = (typed: string) => {
		const shown = model.items;
		const text = createTextModel(line + typed);
		const cursor = { lineNumber: 1, column: line.length + typed.length + 1 };
		const selected = memory.select(text, cursor, shown);
		text.dispose();
		const byProvider = model.getItemsByProvider();
		return [
			selected,
			model.stats.pLabelLen,
			shown.slice(0, 40).map(item => [
				indices.get(item),
				item.score[0],
				createMatches(item.score).map(({ start, end }) => [start, end]),
				item.editInsertEnd.column,
				item.editReplaceEnd.column,
			]),
			shown.length,
			[...model.getIncompleteProvider()].map(provider => providers.indexOf(provider)).sort(),
			providers.map(provider => (byProvider.get(provider) ?? []).slice(0, 40).map(item => indices.get(item))),
		];
	};

	return [describe(''), ...input.steps.map(({ typed, isSkipped, take }) => {
		model.lineContext = { leadingLineContent: line + typed, characterCountDelta: typed.length };
		if (isSkipped) {
			return null;
		}
		const result = describe(typed);
		if (take !== undefined && model.items.length > 0) {
			const text = createTextModel(line + typed);
			memory.memorize(text, { lineNumber: 1, column: line.length + typed.length + 1 }, model.items[take % model.items.length]);
			text.dispose();
		}
		return result;
	})];
}
