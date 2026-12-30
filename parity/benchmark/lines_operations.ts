import { createLinesEditor } from '../upstream/linesOperations.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { createModel, createViewModel } from '../upstream/cursorSetup.js';
import { createTwoLanguages, indentationLanguages, twoLanguageNames, twoLanguagesTokenizer } from '../upstream/indentation.js';
import { check, measure } from './measure.js';

const ids = [
	'editor.action.copyLinesDownAction',
	'editor.action.duplicateSelection',
	'editor.action.moveLinesUpAction',
	'editor.action.moveLinesDownAction',
	'editor.action.indentLines',
	'editor.action.outdentLines',
	'editor.action.insertLineAfter',
	'editor.action.deleteLines',
	'deleteAllLeft',
	'deleteAllRight',
	'editor.action.joinLines',
	'editor.action.reverseLines',
	'editor.action.removeDuplicateLines',
	'editor.action.transpose',
	'editor.action.trimTrailingWhitespace',
	'editor.action.transformToUppercase',
	'editor.action.transformToLowercase',
	'editor.action.transformToTitlecase',
	'editor.action.transformToSnakecase',
	'editor.action.transformToCamelcase',
	'editor.action.transformToPascalcase',
	'editor.action.transformToKebabcase',
	'editor.action.sortLinesAscending',
	'editor.action.sortLinesDescending',
];

/** Something that shows a change of the text. */
function sample(text: string): number {
	let result = text.length;
	for (let i = 0; i < text.length; i += 7) {
		result = (result * 31 + text.charCodeAt(i)) % 1000003;
	}
	return result;
}

TokenizationRegistry.register(twoLanguageNames[0], twoLanguagesTokenizer);
for (const [lines, isVietnamese] of [[100, false], [100000, false], [100000, true]] as const) {
	const service = createTwoLanguages([indentationLanguages[0], indentationLanguages[1]]);
	const content: string[] = [];
	for (let i = 0; i < lines; i += 5) {
		if (isVietnamese) {
			content.push(`Đường phố ở Huế f${i},`, `    Tiếng Việt_có dấu ${i * 7919 % 10007}`, `        trường học gần-nhà, ĐẸP lắm ${i}`, '    ạ', 'Ừ');
			continue;
		}
		content.push(`function f${i}(a, b) {`, `    if (a > ${i}) {`, `        const value${i} = compute(${i * 7919 % 10007}, "text");`, '    }', '}');
	}
	const model = createModel(content.join('\n'), service, { languages: twoLanguageNames });
	model.tokenization.forceTokenization(model.getLineCount());
	const { configuration, viewModel } = createViewModel(model, {}, service);
	const execute = createLinesEditor(model, configuration, viewModel, service);

	/** The cursors stand in every fifth line, or one selects some lines. */
	const rows = (name: string, count: number, selected = 0) => {
		const first = Math.floor(lines / 10) * 5 - Math.floor(count / 2) * 5 + 3;
		const start: Selection[] = [];
		for (let line = first; line < first + count * 5; line += 5) {
			start.push(Selection.fromPositions(new Position(line, 5), new Position(line + selected, 6)));
		}
		for (const id of ids) {
			if (isVietnamese && !/transformTo|sort/.test(id)) {
				continue;
			}
			measure(`${lines} lines, ${name}: ${id.split('.').at(-1)}`, 1, () => {
				viewModel.setSelections('api', start, CursorChangeReason.NotSet);
				execute(id);
				model.undo();
			});
		}
	};

	if (isVietnamese) {
		rows('10000 selected in Vietnamese', 1, 10000);
	} else {
		rows('1 cursor', 1);
	}
	if (lines > 5000 && !isVietnamese) {
		rows('1000 cursors', 1000);
		rows('10000 selected', 1, 10000);
	}
	check(`${lines} lines`, sample(model.getValue()));
	viewModel.dispose();
	model.dispose();
}
