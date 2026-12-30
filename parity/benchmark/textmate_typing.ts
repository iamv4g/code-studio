import { Color } from '../../upstream/src/vs/base/common/color.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { EncodedTokenizationResult, IState, ITokenizationSupport, TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { nullTokenizeEncoded } from '../../upstream/src/vs/editor/common/languages/nullTokenize.js';
import { PieceTreeTextBufferBuilder } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBufferBuilder.js';
import { BalancedBracketSelectors, StateStackImpl, type Grammar } from '../../upstream_packages/vscode-textmate/src/grammar/grammar.js';
import { createCodeModel, Editor, readView } from './editor.js';
import { check, isWanted, keep, measure } from './measure.js';
import { lines, newGrammar, newTheme, registry } from './textmate_example.js';

/** The same work as in `textmate_typing.dart`: what a user does in a large file that a grammar colors, from the key to all that a view reads afterwards. */
const lineCount = 100000;

/** What the workbench of VS Code has between a grammar and the editor: `TextMateTokenizationSupport` and `TokenizationSupportWithLineLimit`, which are not in `upstream/`. */
class TextMateSupport implements ITokenizationSupport {
	constructor(private readonly grammar: Grammar) { }

	getInitialState(): IState { return StateStackImpl.NULL as unknown as IState; }

	tokenize(): never { throw new Error(); }

	createBackgroundTokenizer() { return undefined; }

	tokenizeEncoded(line: string, _hasEOL: boolean, state: IState): EncodedTokenizationResult {
		if (line.length >= 20000) {
			return nullTokenizeEncoded(1, state);
		}
		const before = state as unknown as StateStackImpl;
		const { tokens, fonts, ruleStack, stoppedEarly } = this.grammar.tokenizeLine2(line, before, 500);
		const after = stoppedEarly || before.equals(ruleStack as StateStackImpl) ? before : ruleStack;
		return new EncodedTokenizationResult(tokens, fonts as any, after as unknown as IState);
	}
}

registry.setTheme(newTheme());
const setColors = () => TokenizationRegistry.setColorMap(registry.getColorMap().map(color => color ? Color.fromHex(color) : Color.transparent));
setColors();
TokenizationRegistry.register('code', new TextMateSupport(newGrammar(1, new BalancedBracketSelectors(['*'], [])) as Grammar));

const text = Array.from({ length: lineCount }, (_, i) => lines[i % lines.length]).join('\n');
const open = () => {
	const builder = new PieceTreeTextBufferBuilder();
	builder.acceptChunk(text);
	return createCodeModel(builder.finish());
};

measure('file: open and show the start', 1, () => {
	const model = open();
	keep(readView(model, new Position(1, 1), true));
	model.dispose();
});

let model = open();
function tokenize(): number {
	model.tokenization.resetTokenization();
	model.tokenization.forceTokenization(lineCount);
	return readView(model, new Position(1, 1), true);
}

measure('file: get all tokens and the brackets', 1, () => keep(tokenize()));
check('start', tokenize());

// The end of the line with `let`, in the middle of the file.
const line = Math.floor(lineCount / 2 / 23) * 23 + 9;
const start = new Position(line, model.getLineMaxColumn(line));
const atStart = Selection.fromPositions(start);
let editor = new Editor(model);

/** Upstream needs more for each edit the more was typed before, so that what edits starts with a new model. */
function renew(): void {
	editor.cursors.dispose();
	model.dispose();
	model = open();
	keep(tokenize());
	editor = new Editor(model);
	editor.select(atStart);
}

function undoAll(): void {
	while (model.canUndo()) {
		model.undo();
	}
	keep(editor.show());
}

function type(keys: string[]): void {
	for (const key of keys) {
		editor.type(key);
		keep(editor.show());
	}
}

function row(label: string, keys: string[]): void {
	if (!isWanted('edit')) {
		return;
	}
	renew();
	type(keys);
	// The states behind the cursor are part of it.
	check(label, editor.show() + readView(model, start, true));
	undoAll();
	measure(label, keys.length, () => {
		editor.select(atStart);
		type(keys);
		undoAll();
	});
}

row('edit: type a letter', 'abcdefghijklmnopqrst'.split(''));
// With a comment behind the cursor all lines after it have to be colored again.
row('edit: begin a comment', ['/', '*']);
row('edit: Enter and a letter', ['\n', 'a', '\n', 'a']);
if (isWanted('edit')) {
	const copy = `${text.substring(0, text.indexOf('}\nimport') + 1)}\n`.repeat(4);
	renew();
	measure(`edit: paste ${copy.split('\n').length - 1} lines and undo`, 1, () => {
		editor.select(atStart);
		editor.paste(copy);
		keep(editor.show());
		undoAll();
	});
}

// A page that is not reached yet gets the colors that the lines before it suggest, at once.
if (isWanted('theme')) {
	renew();
	const view = model.onBeforeAttached();
	view.setVisibleLines([{ startLineNumber: line - 25, endLineNumber: line + 24 }], true);
	const readPage = (): number => {
		let sum = 0;
		for (let i = line - 25; i < line + 25; i++) {
			const tokens = model.tokenization.getLineTokens(i);
			for (let j = 0; j < tokens.getCount(); j++) {
				sum += tokens.getEndOffset(j) + tokens.getForeground(j);
			}
		}
		return sum;
	};
	const setTheme = (): void => {
		registry.setTheme(newTheme());
		setColors();
	};

	setTheme();
	check('theme', readPage());
	measure('theme: another one, the page in view', 1, () => {
		setTheme();
		keep(readPage());
	});
	measure('theme: another one, all lines', 1, () => {
		setTheme();
		model.tokenization.forceTokenization(lineCount);
		keep(readPage());
	});
	model.onBeforeDetached(view);
	model.dispose();
}
