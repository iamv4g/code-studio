import '../upstream/browserStandIns.js';
import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { EditorExtensionsRegistry } from '../../upstream/src/vs/editor/browser/editorExtensions.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { BracketMatchingController } from '../../upstream/src/vs/editor/contrib/bracketMatching/browser/bracketMatching.js';
import { CursorUndoRedoController } from '../../upstream/src/vs/editor/contrib/cursorUndo/browser/cursorUndo.js';
import { CommonFindController } from '../../upstream/src/vs/editor/contrib/find/browser/findController.js';
import { MultiCursorSelectionController, SelectionHighlighter } from '../../upstream/src/vs/editor/contrib/multicursor/browser/multicursor.js';
import { createCodeEditorServices, instantiateTestCodeEditor } from '../../upstream/src/vs/editor/test/browser/testCodeEditor.js';
import { instantiateTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';
import { ServiceCollection } from '../../upstream/src/vs/platform/instantiation/common/serviceCollection.js';
import { IStorageService, InMemoryStorageService } from '../../upstream/src/vs/platform/storage/common/storage.js';
import { IClipboardService } from '../../upstream/src/vs/platform/clipboard/common/clipboardService.js';
import { IHoverService } from '../../upstream/src/vs/platform/hover/browser/hover.js';
import { INotificationService } from '../../upstream/src/vs/platform/notification/common/notification.js';
import { check, measure } from './measure.js';

const lines = 100000;
const store = new DisposableStore();
const services = createCodeEditorServices(store, new ServiceCollection(
	[IStorageService, store.add(new InMemoryStorageService())], [IClipboardService, {} as any], [IHoverService, {} as any],
	[INotificationService, { prompt: () => { } } as any],
));
const content: string[] = [];
for (let i = 0; i < lines; i += 10) {
	content.push(
		`function f${i}(a, b) {`, `    if (a > ${i}) {`, `        const value${i} = compute(${i * 7919 % 10007}, "text");`, '    }', '',
		'    /*', '     * A comment', '     */', `    return value${i};`, '}',
	);
}
const text = store.add(instantiateTextModel(services, content.join('\n')));
const editor = store.add(instantiateTestCodeEditor(services, text)) as any;
const find = editor.registerAndInstantiateContribution(CommonFindController.ID, CommonFindController);
find.highlightFindOptions = () => { };
editor.registerAndInstantiateContribution(MultiCursorSelectionController.ID, MultiCursorSelectionController);
editor.registerAndInstantiateContribution(SelectionHighlighter.ID, SelectionHighlighter);
// What else hears of each move in the port
editor.registerAndInstantiateContribution(CursorUndoRedoController.ID, CursorUndoRedoController);
editor.registerAndInstantiateContribution(BracketMatchingController.ID, BracketMatchingController);
const actions = new Map([...EditorExtensionsRegistry.getEditorActions()].map(action => [action.id, action]));

const row = (name: string, id: string, start: Selection[], times = 1) => {
	const action = actions.get(id)!;
	measure(name, 1, () => {
		editor.setSelections(start);
		for (let i = 0; i < times; i++) {
			services.invokeFunction(accessor => action.run(accessor, editor, {}));
		}
	});
	check(name, editor.getSelections().length);
};

const cursors = (count: number) => Array.from({ length: count }, (_, i) => new Selection(i + 1, 1, i + 1, 1));
const words = (count: number) => Array.from({ length: count }, (_, i) => new Selection(i * 10 + 3, 24 + `${i}`.length, i * 10 + 3, 24 + `${i}`.length));
const middle = lines / 2 + 3;
const word = new Selection(middle, 28, middle, 28);
const selected = new Selection(middle, 28, middle, 35);

const below = 'editor.action.insertCursorBelow';
const next = 'editor.action.addSelectionToNextFindMatch';
const many = cursors(10000);
measure('set 10000 cursors', 1, () => editor.setSelections(many));
for (const count of [1, 1000, 5000]) {
	row(`${count} cursors: one below`, below, cursors(count));
}
row('a cursor below, 200 times', below, cursors(1), 200);
row('10000 lines: cursors at the ends', 'editor.action.insertCursorAtEndOfEachLineSelected', [new Selection(1, 1, 10000, 5)]);
row('the next match', next, [selected]);
row('the word, then 200 matches', next, [word], 201);
row('the match before', 'editor.action.addSelectionToPreviousFindMatch', [selected]);
row('skip a match', 'editor.action.moveSelectionToNextFindMatch', [selected]);
row('all 10000 matches', 'editor.action.selectHighlights', [selected]);
row('the word at 1000 cursors', next, words(1000));
// What the marks of the other places cost with each move: one of 999 matches, one that is there once, and without a selection.
const moves = (name: string, places: Selection[]) => {
	let i = 0;
	measure(name, 1, () => editor.setSelection(places[i++ % places.length]));
	editor.setSelection(places[0]);
	check(name, text.getAllDecorations().filter(it => it.options.className === 'selectionHighlight').length);
};
moves('select a frequent word', [new Selection(middle, 28, middle, 35), new Selection(middle, 9, middle, 14)]);
moves('select a word that is there once', [new Selection(middle, 15, middle, 25), new Selection(middle, 15, middle, 24)]);
moves('move without a selection', [new Selection(middle, 15, middle, 15), new Selection(middle, 16, middle, 16)]);
store.dispose();
