import { SortLinesCommand } from '../../upstream/src/vs/editor/contrib/linesOperations/browser/sortLinesCommand.js';

// Upstream has the order of the language of the machine; the port has that of English on each.
const { compare } = new Intl.Collator('en');
(SortLinesCommand as any)._COLLATOR = { value: { compare } };

/** Sorts texts as the lines of an editor, and says which are equal to the one before them. */
export function collation(texts: string[]): unknown {
	const sorted = texts.slice().sort(compare);
	return [sorted, sorted.map((text, i) => i > 0 && compare(sorted[i - 1], text) === 0)];
}
