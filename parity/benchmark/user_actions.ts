import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { TrackedRangeStickiness } from '../../upstream/src/vs/editor/common/model.js';
import { PieceTreeTextBufferBuilder } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBufferBuilder.js';
import { ModelDecorationOptions } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { createCodeModel, Editor, readView, Tokenizer } from './editor.js';
import { check, isWanted, keep, measure } from './measure.js';

const tokenizer = new Tokenizer();
TokenizationRegistry.register('code', tokenizer);

/** Ten lines with two functions of brackets inside each other. */
const block = (i: number, comment: string) => [
	`/** ${comment} ${i}. */`,
	`function f${i}(a, b) {`,
	`    if (a[0] > ${i}) {`,
	`        const value${i} = compute(${i * 7919 % 10007}, "text");`,
	`        call({ x: [1, value${i}], y: b }, 3); // ${comment}`,
	'',
	`        return value${i} * 2;`,
	'    }',
	'    return b(a);',
	'}',
];

function code(lines: number, comment: string): string {
	const text: string[] = [];
	for (let i = 0; i < lines; i += 10) {
		text.push(...block(i, comment));
	}
	return text.join('\n');
}

const english = 'Adds the values up for the line';
for (const [name, text] of [
	['100 lines', code(100, english)],
	['100000 lines', code(100000, english)],
	['100000 lines with Vietnamese', code(100000, 'Tính tổng các giá trị ở dòng')],
	['a line of 100000 characters', 'function f(a,b){if(a[0]>1){return compute(12,"text")}}'.repeat(2000).substring(0, 100000)],
] as const) {
	if (!isWanted(name)) {
		continue;
	}
	const isOneLine = !text.includes('\n');
	const chunks: string[] = [];
	for (let i = 0; i < text.length; i += 65536) {
		chunks.push(text.substring(i, i + 65536));
	}
	const open = () => {
		const builder = new PieceTreeTextBufferBuilder();
		for (const chunk of chunks) {
			builder.acceptChunk(chunk);
		}
		return createCodeModel(builder.finish());
	};

	measure(`${name}: open and show the start`, 1, () => {
		const model = open();
		keep(readView(model, new Position(1, 1), true));
		model.dispose();
	});

	let model = open();
	const lines = model.getLineCount();
	const tokenize = () => {
		model.tokenization.resetTokenization();
		model.tokenization.forceTokenization(lines);
		tokenizer.store.backgroundTokenizationFinished();
		return readView(model, new Position(1, 1), true);
	};
	measure(`${name}: get all tokens and the brackets`, 1, () => keep(tokenize()));
	check(`${name}: start`, tokenize());

	// The end of the line with `compute`, or the place behind one in the middle.
	const line = isOneLine ? 1 : Math.floor(lines / 20) * 10 + 4;
	const start = new Position(line, isOneLine ? text.indexOf('compute(', 50000) + 9 : model.getLineMaxColumn(line));
	const atStart = Selection.fromPositions(start);
	let editor = new Editor(model);
	/** Upstream needs more for each edit the more was typed before, so that what edits starts with a new model. */
	const renew = () => {
		editor.cursors.dispose();
		model.dispose();
		model = open();
		keep(tokenize());
		editor = new Editor(model);
		editor.select(atStart);
	};
	const undoAll = () => {
		while (model.canUndo()) {
			model.undo();
		}
		keep(editor.show());
	};
	/** Runs `keys` keys from the start and takes all back, in a new model after `prepare`. */
	const row = (label: string, keys: number, run: () => void, { selection = atStart, prepare = () => { } } = {}) => {
		renew();
		prepare();
		measure(`${name}: ${label}`, keys, () => {
			editor.select(selection);
			run();
			undoAll();
		});
	};
	const type = (keys: readonly string[]) => {
		for (const key of keys) {
			editor.type(key);
			keep(editor.show());
		}
	};
	const letters = 'abcdefghijklmnopqrst'.substring(0, isOneLine ? 4 : 20).split('');
	const deleteLeft = () => {
		editor.deleteLeft();
		keep(editor.show());
	};

	row('type a letter', letters.length, () => type(letters));
	row('type a pair', 2, () => type(['(', ')']));
	row('Enter and a letter', 4, () => type(['\n', 'a', '\n', 'a']));
	row('delete a character', letters.length, () => letters.forEach(deleteLeft));

	renew();
	type('one two(3)\nfour five\n{six'.split(''));
	check(`${name}: typed`, editor.show());
	let steps = 0;
	for (; model.canUndo(); steps++) {
		model.undo();
	}
	check(`${name}: steps`, steps);
	measure(`${name}: undo and redo a step`, 2 * steps, () => {
		while (model.canRedo()) {
			model.redo();
			keep(editor.show());
		}
		while (model.canUndo()) {
			model.undo();
			keep(editor.show());
		}
	});

	for (const count of isOneLine ? [] : lines > 1000 ? [100, 10000] : [100]) {
		const copy = code(count, english) + '\n';
		row(`paste ${count} lines and undo`, 1, () => {
			editor.paste(copy);
			keep(editor.show());
		});
	}
	if (!isOneLine) {
		row('delete 50 lines and undo', 1, deleteLeft, { selection: new Selection(line - 25, 1, line + 25, 1) });
		measure(`${name}: show another page`, 1, i => {
			keep(readView(model, new Position(i * 7919 % lines + 1, 1), true));
		});
	}

	measure(`${name}: find the next match`, 1, () => {
		keep(model.findNextMatch('compute', start, false, false, null, false)!.range.startColumn);
	});
	measure(`${name}: find the places of a letter`, 1, () => {
		keep(model.findMatches('e', true, false, false, null, false, 19999).length);
	});
	const options = ModelDecorationOptions.register({
		description: 'find-match', className: 'findMatch', stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges, zIndex: 10,
	});
	let ids: string[] = [];
	const find = () => {
		const matches = model.findMatches('compute', true, false, false, null, false, 19999);
		ids = model.deltaDecorations(ids, matches.map(({ range }) => ({ range, options })));
		return matches;
	};
	measure(`${name}: find a text and mark the matches`, 1, () => keep(find().length));
	const matches = find();
	check(`${name}: matches`, matches.length);
	check(`${name}: marked`, editor.show());
	row('type a letter beside marked matches', letters.length, () => type(letters), {
		prepare: () => {
			ids = [];
			find();
		},
	});

	const edits = matches.map(({ range }) => ({ range, text: 'calculate' }));
	row('replace all matches and undo', 1, () => {
		model.pushStackElement();
		model.pushEditOperations([atStart], edits, () => null);
		model.pushStackElement();
		keep(editor.show());
	});
	check(`${name}: text`, model.getValue() === text ? model.getValueLength() : -1);
	editor.cursors.dispose();
	model.dispose();
}
