import '../upstream/browserStandIns.js';
import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { FindModelBoundToEditorModel } from '../../upstream/src/vs/editor/contrib/find/browser/findModel.js';
import { FindReplaceState } from '../../upstream/src/vs/editor/contrib/find/browser/findState.js';
import { createCodeEditorServices, instantiateTestCodeEditor } from '../../upstream/src/vs/editor/test/browser/testCodeEditor.js';
import { instantiateTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';
import { check, measure } from './measure.js';

for (const lines of [100, 100000]) {
	const store = new DisposableStore();
	const services = createCodeEditorServices(store);
	const content: string[] = [];
	for (let i = 0; i < lines; i += 10) {
		content.push(
			`function f${i}(a, b) {`, `    if (a > ${i}) {`, `        const value${i} = compute(${i * 7919 % 10007}, "text");`, '    }', '',
			'    /*', '     * A comment', '     */', `    return value${i};`, '}',
		);
	}
	const text = store.add(instantiateTextModel(services, content.join('\n')));
	const editor = store.add(instantiateTestCodeEditor(services, text));
	const state = store.add(new FindReplaceState());
	state.change({ searchString: 'compute' }, false);
	const model = store.add(new FindModelBoundToEditorModel(editor as any, state));
	const middle = lines / 2 + 3;
	const row = (name: string, run: () => void) => {
		measure(`${lines} lines: ${name}`, 1, run);
		check(`${lines} lines: ${name}`, state.matchesCount);
	};

	// Of each line ten there is one, two, or six and more
	for (const [longer, shorter] of [['compute', 'comput'], ['value1', 'value'], ['co', 'c']]) {
		row(`look for ${shorter}, then ${longer}`, () => {
			state.change({ searchString: shorter }, true);
			state.change({ searchString: longer }, true);
		});
	}
	row('look for a word that is not there', () => {
		state.change({ searchString: 'computer' }, true);
		state.change({ searchString: 'computers' }, true);
	});
	row('look for a regular expression', () => {
		state.change({ searchString: 'comp\\w+\\(', isRegex: true }, true);
		state.change({ searchString: 'comp\\w+', isRegex: true }, true);
	});
	state.change({ searchString: 'compute', isRegex: false }, false);
	row('the next match', () => {
		editor.setSelection(new Selection(middle, 1, middle, 1));
		model.moveToNextMatch();
	});
	row('the match before', () => {
		editor.setSelection(new Selection(middle, 1, middle, 1));
		model.moveToPrevMatch();
	});
	row('a letter in the text', () => {
		editor.setSelection(new Selection(middle, 1, middle, 1));
		editor.trigger('keyboard', 'type', { text: 'x' });
		model['_updateDecorationsScheduler'].flush();
		text.undo();
		model['_updateDecorationsScheduler'].flush();
	});
	state.change({ replaceString: 'calculate' }, false);
	row('replace one', () => {
		model['_updateDecorationsScheduler'].flush();
		editor.setSelection(new Selection(middle, 24, middle, 31));
		model.moveToMatch(Math.floor(lines / 20));
		model.replace();
		text.undo();
	});
	row('replace all', () => {
		// After the undo it still has the count of before, and does nothing without a match
		model['_updateDecorationsScheduler'].flush();
		model.replaceAll();
		text.undo();
	});
	store.dispose();
}
