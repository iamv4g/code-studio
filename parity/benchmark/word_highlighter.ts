import '../upstream/browserStandIns.js';
import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { ResourceMap } from '../../upstream/src/vs/base/common/map.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { TextualDocumentHighlightProvider } from '../../upstream/src/vs/editor/contrib/wordHighlighter/browser/textualHighlightProvider.js';
import { WordHighlighterContribution } from '../../upstream/src/vs/editor/contrib/wordHighlighter/browser/wordHighlighter.js';
import { CancellationToken } from '../../upstream/src/vs/base/common/cancellation.js';
import { createCodeEditorServices, instantiateTestCodeEditor } from '../../upstream/src/vs/editor/test/browser/testCodeEditor.js';
import { instantiateTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';
import { check, measure } from './measure.js';

const lines = 100000;
const store = new DisposableStore();
const services = createCodeEditorServices(store);
const content: string[] = [];
for (let i = 0; i < lines; i += 10) {
	content.push(
		`function f${i}(a, b) {`, `    if (a > ${i}) {`, `        const value${i} = compute(${i * 7919 % 10007}, "text");`, '    }', '',
		'    /*', '     * A comment', '     */', `    return value${i};`, '}',
	);
}
content[50007] = '     e';
const text = store.add(instantiateTextModel(services, content.join('\n')));
const editor = store.add(instantiateTestCodeEditor(services, text)) as any;
const highlighter = (editor.registerAndInstantiateContribution(WordHighlighterContribution.ID, WordHighlighterContribution) as any).wordHighlighter;
const provider = new TextualDocumentHighlightProvider();
const cursor = (line: number, column: number) => new Selection(line, column, line, column);
const middle = lines / 2 + 3;

// What is done after the pause, without the promises in between.
const mark = () => {
	highlighter._stopAll();
	const found = provider.provideDocumentHighlights(text, editor.getPosition(), CancellationToken.None) as any;
	highlighter.workerRequestValue = new ResourceMap([[text.uri, found]] as any);
	highlighter.renderDecorations();
};
const words = (name: string, places: Selection[]) => {
	let i = 0;
	measure(name, 1, () => {
		editor.setSelection(places[i++ % places.length]);
		mark();
	});
	editor.setSelection(places[0]);
	mark();
	check(name, new Set(text.getAllDecorations().filter(it => it.options.className === 'wordHighlightText').map(it => String(it.range))).size);
};
const moves = (name: string) => {
	let i = 0;
	measure(name, 1, () => editor.setSelection(cursor(middle, 15 + i++ % 2)));
};
const scrolls = (name: string, step: number) => {
	const height = lines * 15;
	let i = 0;
	measure(name, 1, () => editor.setScrollTop(i++ * step % height));
};
words('a word that is there once', [cursor(middle, 15), cursor(middle + 10, 15)]);
words('a word of one letter that is there once', [cursor(50008, 6), cursor(middle, 15)]);
moves('a move with the mark of one word');
scrolls('a scroll by 3 lines with the mark of one word', 45);
words('a frequent word', [cursor(middle, 28), cursor(middle, 9)]);
moves('a move with the marks of a frequent word');
scrolls('a scroll by 3 lines with a frequent word', 45);
scrolls('a scroll to another place with a frequent word', 611953);
store.dispose();
