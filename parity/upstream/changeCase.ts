import './browserStandIns.js';
import { CamelCaseAction, KebabCaseAction, LowerCaseAction, PascalCaseAction, SnakeCaseAction, TitleCaseAction, UpperCaseAction } from '../../upstream/src/vs/editor/contrib/linesOperations/browser/linesOperations.js';

const kBlockLength = 0x80;

/** Upstream leaves out each second underscore of `a_b_c_d`, because the expression takes the letter behind one with it. */
export function replaceEachUnderscore(): void {
	(KebabCaseAction as any).underscoreBoundary = { get: () => /(?<=\S)()(_)()(?=\S)/gm, isSupported: () => true };
}

const actions = [UpperCaseAction, LowerCaseAction, TitleCaseAction, SnakeCaseAction, CamelCaseAction, PascalCaseAction, KebabCaseAction].map(action => new action() as any);

/** Takes a text, the number of a block of characters, or a list of characters. */
export function changeCase(input: number | string | number[]): unknown {
	replaceEachUnderscore();
	let text = '';
	if (typeof input === 'string') {
		text = input;
	} else {
		const block = typeof input === 'number' ? Array.from({ length: kBlockLength }, (_, i) => input * kBlockLength + i) : input;
		for (const i of block) {
			if (i < 0xd800 || i > 0xdfff) {
				text += `a${String.fromCodePoint(i)}Bb ${String.fromCodePoint(i)}c-aΣ${String.fromCodePoint(i)}a ${String.fromCodePoint(i)}Σ `;
			}
		}
	}
	return actions.map(action => action._modifyText(text, ''));
}
