import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CommandExecutor } from '../../upstream/src/vs/editor/common/cursor/cursor.js';
import { TypeOperations } from '../../upstream/src/vs/editor/common/cursor/cursorTypeOperations.js';
import { CursorConfiguration, EditOperationType } from '../../upstream/src/vs/editor/common/cursorCommon.js';
import { TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { computeOptions, createModel } from '../upstream/cursorSetup.js';
import { createTwoLanguages, indentationLanguages, twoLanguageNames, twoLanguagesTokenizer } from '../upstream/indentation.js';
import { check, measure } from './measure.js';

TokenizationRegistry.register(twoLanguageNames[0], twoLanguagesTokenizer);
for (const [name, lines, tail] of [
	['100 lines', 100, ''],
	['100000 lines', 100000, ''],
	['lines of 2000 characters', 100, ' + f(a)'.repeat(280)],
] as const) {
	const configurations = createTwoLanguages(indentationLanguages);
	const text: string[] = [];
	for (let i = 0; i < lines; i += 5) {
		text.push(
			`function f${i}(a, b) {`,
			`    if (a > ${i}) {`,
			`        const value${i} = compute(${i * 7919 % 10007}, "text")${tail};`,
			'    }',
			'}',
		);
	}
	const model = createModel(text.join('\n'), configurations, { languages: twoLanguageNames });
	model.tokenization.forceTokenization(model.getLineCount());
	const config = new CursorConfiguration(twoLanguageNames[0], model.getOptions(), { options: computeOptions({}) } as any, configurations);

	/** Types `keys` with a cursor at the end of the third line of each of `count` blocks in the middle of the text, and takes it back. */
	const type = (keys: string, count: number) => {
		const first = Math.floor(lines / 10) * 5 - Math.floor(count / 2) * 5 + 3;
		let selections: Selection[] = [];
		for (let line = first; line < first + count * 5; line += 5) {
			selections.push(Selection.fromPositions(new Position(line, model.getLineMaxColumn(line))));
		}
		let type = EditOperationType.Other;
		const closed: Range[] = [];
		for (const key of keys) {
			const result = TypeOperations.typeWithInterceptors(false, type, config, model, selections, closed, key);
			if (result.shouldPushStackElementBefore) {
				model.pushStackElement();
			}
			selections = CommandExecutor.executeCommands(model, selections, result.commands)!;
			if (result.shouldPushStackElementAfter) {
				model.pushStackElement();
			}
			type = result.type;
			// As the view, which shows the line.
			for (const selection of selections) {
				model.tokenization.forceTokenization(selection.positionLineNumber);
			}
		}
		while (model.canUndo()) {
			model.undo();
		}
	};
	const row = (key: string, keys: string, count: number) =>
		measure(`${name}, ${count} cursors: ${key}`, keys.length * count, () => type(keys, count));

	const letters = 'abcdefghijklmnopqrst';
	row('type a letter', letters, 1);
	row('type a bracket', '(((', 1);
	row('Enter and a letter', '\na\na', 1);
	if (lines > 5000) {
		row('type a letter', letters, 1000);
		row('type a bracket', '(((', 1000);
		row('Enter and a letter', '\na\na', 1000);
	}
	check(name, model.getValueLength());
	model.dispose();
}
