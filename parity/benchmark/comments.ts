import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { commentRules, createCommentsEditor } from '../upstream/comments.js';
import { createModel, createViewModel } from '../upstream/cursorSetup.js';
import { createTwoLanguages, twoLanguageNames, twoLanguagesTokenizer } from '../upstream/indentation.js';
import { check, measure } from './measure.js';

const ids = [
	'editor.action.blockComment',
	'editor.action.commentLine',
	'editor.action.addCommentLine',
	'editor.action.removeCommentLine',
];

TokenizationRegistry.register(twoLanguageNames[0], twoLanguagesTokenizer);
for (const lines of [100, 100000]) {
	const service = createTwoLanguages(commentRules.slice(0, 2).map(comments => ({ comments })));
	const content: string[] = [];
	for (let i = 0; i < lines; i += 5) {
		content.push(`function f${i}(a, b) {`, `    if (a > ${i}) {`, `        const value${i} = compute(${i * 7919 % 10007}, "text");`, '    }', '}');
	}
	const model = createModel(content.join('\n'), service, { languages: twoLanguageNames });
	model.tokenization.forceTokenization(model.getLineCount());
	const { configuration, viewModel } = createViewModel(model, {}, service);
	const execute = createCommentsEditor(model, configuration, viewModel, service);

	/** The cursors stand in every fifth line, or one selects some lines. */
	const rows = (name: string, count: number, selected = 0) => {
		const first = selected > 0 ? 1 : Math.floor(lines / 10) * 5 - Math.floor(count / 2) * 5 + 3;
		const start: Selection[] = [];
		for (let line = first; line < first + count * 5; line += 5) {
			start.push(Selection.fromPositions(new Position(line, 5), selected > 0 ? new Position(selected, 1) : new Position(line, 5)));
		}
		for (const id of ids) {
			measure(`${lines} lines, ${name}: ${id.split('.').at(-1)}`, 1, () => {
				viewModel.setSelections('api', start, CursorChangeReason.NotSet);
				execute(id);
				model.undo();
			});
		}
		// With comments there
		viewModel.setSelections('api', start, CursorChangeReason.NotSet);
		execute('editor.action.commentLine');
		measure(`${lines} lines, ${name}: commentLine again`, 1, () => {
			viewModel.setSelections('api', start, CursorChangeReason.NotSet);
			execute('editor.action.commentLine');
			model.undo();
		});
		model.undo();
	};

	rows('1 cursor', 1);
	if (lines > 5000) {
		rows('1000 cursors', 1000);
		rows('all selected', 1, lines);
	}
	check(`${lines} lines`, model.getValue().length);
	viewModel.dispose();
	model.dispose();
}
