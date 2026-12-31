import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { createCaretEditor } from '../upstream/caretCommands.js';
import { createModel, createViewModel } from '../upstream/cursorSetup.js';
import { createTwoLanguages, twoLanguageNames } from '../upstream/indentation.js';
import { check, measure } from './measure.js';

const lines = 100000;
const ids = [
	'editor.action.moveCarretLeftAction',
	'editor.action.transposeLetters',
	'expandLineSelection',
	'cursorWordPartLeft',
	'cursorWordPartRight',
	'deleteWordPartLeft',
];
const service = createTwoLanguages([{}, {}]);
const content: string[] = [];
for (let i = 0; i < lines; i += 5) {
	content.push(`function f${i}(a, b) {`, `    if (a > ${i}) {`, `        const someValue${i} = compute_it(${i * 7919 % 10007}, "text");`, '    }', '}');
}
const model = createModel(content.join('\n'), service, { languages: twoLanguageNames });
const { configuration, viewModel } = createViewModel(model, {}, service);
const execute = createCaretEditor(model, configuration, viewModel, service, false);

/** The cursors stand in every fifth line, before the last word of a name. */
const rows = (name: string, count: number, ids: string[]) => {
	const first = Math.floor(lines / 10) * 5 - Math.floor(count / 2) * 5 + 3;
	for (const id of ids) {
		const length = id === 'editor.action.moveCarretLeftAction' ? 3 : 0;
		const start: Selection[] = [];
		for (let line = first; line < first + count * 5; line += 5) {
			start.push(new Selection(line, 20, line, 20 + length));
		}
		measure(`${name}: ${id.split('.').at(-1)}`, 1, () => {
			viewModel.setSelections('api', start, CursorChangeReason.NotSet);
			execute(id);
			model.undo();
		});
	}
};

rows('1 cursor', 1, [...ids, 'editor.action.insertFinalNewLine']);
rows('1000 cursors', 1000, ids);
check('length', model.getValue().length);
viewModel.dispose();
model.dispose();
