import { ShiftCommand } from '../../upstream/src/vs/editor/common/commands/shiftCommand.js';
import { trimTrailingWhitespace } from '../../upstream/src/vs/editor/common/commands/trimTrailingWhitespaceCommand.js';
import { EditorAutoIndentStrategy } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorConfiguration } from '../../upstream/src/vs/editor/common/cursorCommon.js';
import { IEditOperationBuilder } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { getGoodIndentForLine, getIndentActionForType, getIndentForEnter, IIndentConverter } from '../../upstream/src/vs/editor/common/languages/autoIndent.js';
import { getEnterAction } from '../../upstream/src/vs/editor/common/languages/enterAction.js';
import { computeOptions, createConfigurations, createModel } from '../upstream/cursorSetup.js';
import { indentationLanguages } from '../upstream/indentation.js';
import { check, keep, measure } from './measure.js';

const count = 1000;
const lines = 60000;
const configurations = createConfigurations(indentationLanguages[0]);
const text: string[] = [];
for (let i = 0; i < lines; i += 6) {
	text.push(
		`function f${i}(a, b) {`,
		`  if (a > ${i}) {`,
		`    const value${i} = compute(${i * 7919 % 10007}, "text");  `,
		'    ',
		'  }',
		'}',
	);
}
const model = createModel(text.join('\n'), configurations);
const converter: IIndentConverter = {
	shiftIndent: s => ShiftCommand.shiftIndent(s, s.length + 1, 4, 2, true),
	unshiftIndent: s => ShiftCommand.unshiftIndent(s, s.length + 1, 4, 2, true),
};
const full = EditorAutoIndentStrategy.Full;
const config = new CursorConfiguration('plaintext', model.getOptions(), { options: computeOptions({ autoIndent: 'full' }) } as any, configurations);

const endOf = (line: number) => {
	const column = model.getLineMaxColumn(line);
	return new Range(line, column, line, column);
};
/** The line `offset` of the block `i`. */
const lineOf = (i: number, offset: number) => i % (lines / 6) * 6 + offset;

let sum = 0;
measure('Enter behind a bracket and behind a statement', 2 * count, () => {
	for (let i = 0; i < count; i++) {
		for (const offset of [2, 3]) {
			const range = endOf(lineOf(i * 7, offset));
			sum += getEnterAction(full, model, range, configurations)?.appendText.length ?? 0;
			sum += getIndentForEnter(full, model, range, converter, configurations)?.afterEnter.length ?? 0;
		}
	}
});
measure('type a closing bracket and a letter', 2 * count, () => {
	for (let i = 0; i < count; i++) {
		for (const character of ['}', 'a']) {
			sum += getIndentActionForType(config, model, endOf(lineOf(i * 7, 4)), character, converter, configurations)?.length ?? 0;
		}
	}
});
measure('the good indentation of a line', count, () => {
	for (let i = 0; i < count; i++) {
		sum += getGoodIndentForLine(full, model, 'plaintext', lineOf(i * 7, 5), converter, configurations)!.length;
	}
});
let length = 0;
const builder: IEditOperationBuilder = {
	addEditOperation: (_range, text) => { length += text?.length ?? 0; },
	addTrackedEditOperation: (_range, text) => { length += text?.length ?? 0; },
	trackSelection: () => '',
};
measure('indent and outdent a line of a selection', 2 * count, () => {
	for (const isUnshift of [false, true]) {
		new ShiftCommand(new Selection(1, 1, count, 1), { isUnshift, tabSize: 4, indentSize: 2, insertSpaces: true, useTabStops: true, autoIndent: full }, configurations).getEditOperations(model, builder);
	}
});
measure('look for white space at the end of a line', lines, () => {
	sum += trimTrailingWhitespace(model, [], true).length;
});
keep(sum + length);

const enter = getIndentForEnter(full, model, endOf(2), converter, configurations)!;
check('Enter', enter.beforeEnter.length * 10 + enter.afterEnter.length);
check('trimmed lines', trimTrailingWhitespace(model, [], true).length);
model.dispose();
