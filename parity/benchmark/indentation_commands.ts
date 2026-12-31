import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { createModel, createViewModel } from '../upstream/cursorSetup.js';
import { createTwoLanguages, indentationLanguages, longStringsTokenizer, twoLanguageNames } from '../upstream/indentation.js';
import { createIndentationEditor } from '../upstream/indentationCommands.js';
import { check, measure } from './measure.js';

TokenizationRegistry.register(twoLanguageNames[0], longStringsTokenizer);
for (const lines of [100, 100000]) {
	// Right, and with every line at the start
	for (const isRight of [true, false]) {
		const service = createTwoLanguages(indentationLanguages.slice(0, 2));
		const indent = (count: number) => isRight ? ' '.repeat(count) : '';
		const content: string[] = [];
		for (let i = 0; i < lines; i += 10) {
			content.push(
				`function f${i}(a, b) {`, `${indent(4)}if (a > ${i}) {`, `${indent(8)}const value${i} = compute(${i * 7919 % 10007}, "text");`, `${indent(4)}}`, '',
				`${indent(4)}/*`, `${indent(4)} * A comment`, `${indent(4)} */`, `${indent(4)}return value${i};`, '}',
			);
		}
		const model = createModel(content.join('\n'), service, { languages: twoLanguageNames });
		model.tokenization.forceTokenization(model.getLineCount());
		const { configuration, viewModel } = createViewModel(model, {}, service);
		const execute = createIndentationEditor(model, configuration, viewModel, service);

		const row = (name: string, id: string, count: number) => {
			const start: Selection[] = [];
			for (let i = 0; i < count; i++) {
				start.push(Selection.fromPositions(new Position((Math.floor(lines / 20) - Math.floor(count / 2) + i) * 10 + 3, 1)));
			}
			const version = model.getVersionId();
			measure(`${lines} lines, ${isRight ? 'right' : 'wrong'}: ${name}`, 1, () => {
				viewModel.setSelections('api', start, CursorChangeReason.NotSet);
				execute(id);
				if (model.getVersionId() !== version) {
					model.undo();
				}
			});
		};

		row('reindentlines', 'editor.action.reindentlines', 1);
		const selected = 'editor.action.reindentselectedlines';
		row('reindentselectedlines', selected, 1);
		if (lines > 10000) {
			row('reindentselectedlines, 1000 cursors', selected, 1000);
		}
		if (isRight) {
			row('indentationToTabs', 'editor.action.indentationToTabs', 1);
			row('indentationToSpaces', 'editor.action.indentationToSpaces', 1);
		}
		check(`${lines} lines, ${isRight}`, model.getValue().length);
		viewModel.dispose();
		model.dispose();
	}
}
