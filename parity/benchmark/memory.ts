import { IDisposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { IBackgroundTokenizationStore, TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { PieceTreeTextBufferBuilder } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBufferBuilder.js';
import { ModelDecorationOptions, TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { BackgroundTokenizationState } from '../../upstream/src/vs/editor/common/tokenizationTextModelPart.js';
import { createCodeModel, Editor, readView, Tokenizer } from './editor.js';
import { check, keep } from './measure.js';

/**
 * Collects all garbage and returns the bytes that are still in use. V8 frees what
 * lies behind a typed array beside the program, and counts it as gone only in the
 * next collection. So this collects twice.
 */
async function collect(): Promise<number> {
	const { gc } = globalThis as unknown as { gc(): void };
	gc();
	await new Promise(resolve => setTimeout(resolve, 50));
	gc();
	const { heapUsed, external } = process.memoryUsage();
	return heapUsed + external;
}

/** Waits until the heap does not get smaller any more, as `memory.dart`. */
async function settle(): Promise<number> {
	let last = await collect();
	for (let same = 0; same < 4;) {
		await new Promise(resolve => setTimeout(resolve, 400));
		const now = await collect();
		same = now < last - 20000 ? 0 : same + 1;
		last = now;
	}
	return last;
}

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

/** Gives the text in parts of about 64 KB, as a file is read. */
function open(lines: number, comment: string): TextModel {
	const builder = new PieceTreeTextBufferBuilder();
	let part = '';
	// Through a buffer: otherwise V8 keeps the parts of which it is made.
	const accept = () => {
		builder.acceptChunk(Buffer.from(part).toString());
		part = '';
	};
	for (let i = 0; i < lines; i += 10) {
		part += (i > 0 ? '\n' : '') + block(i, comment).slice(0, lines).join('\n');
		if (part.length > 65536) {
			accept();
		}
	}
	accept();
	return createCodeModel(builder.finish());
}

const options = ModelDecorationOptions.register({ description: 'match', className: 'match' });

/**
 * The language of all models. It is registered once, before the first of them,
 * because each registration resets the tokens of the models that are open.
 */
class Language {
	/** It holds the tokens of its last model. */
	private tokenizer: Tokenizer | null = new Tokenizer();
	private registration: IDisposable | null = TokenizationRegistry.register('code', this.tokenizer!);

	/** Opens a model with `open`, and returns it with the store of its tokens. */
	use(open: () => TextModel): [TextModel, IBackgroundTokenizationStore] {
		return [open(), this.tokenizer!.store];
	}

	close(): void {
		this.registration!.dispose();
		this.registration = this.tokenizer = null;
	}
}

/** What a user does, and the model that it needs. */
class Work {
	/** Where the background says that the model has all its tokens. */
	private store: IBackgroundTokenizationStore | null = null;
	private model: TextModel | null = null;
	private editor: Editor | null = null;
	private ids: string[] = [];
	readonly results = new Map<string, number>();

	constructor(private readonly language: Language, private readonly lines: number, private readonly comment: string) { }

	readonly steps: [string, () => void][] = [
		['opened, with the start shown', () => {
			[this.model, this.store] = this.language.use(() => open(this.lines, this.comment));
			keep(readView(this.model, new Position(1, 1), true));
		}],
		['all lines have tokens', () => {
			this.model!.tokenization.forceTokenization(this.lines);
			this.store!.backgroundTokenizationFinished();
			keep(readView(this.model!, new Position(1, 1), true));
		}],
		['decorations', () => {
			const count = Math.min(10000, this.lines);
			const step = Math.floor(this.lines / count);
			this.ids = this.model!.deltaDecorations(this.ids, Array.from({ length: count }, (_, i) => ({ range: new Range(1 + i * step, 1, 1 + i * step, 5), options })));
			this.results.set('decorations', this.ids.length);
		}],
		['without them again', () => { this.ids = this.model!.deltaDecorations(this.ids, []); }],
		['after typing', () => {
			const editor = this.editor = new Editor(this.model!);
			const places = Math.min(1000, Math.max(1, Math.floor(this.lines / 10)));
			for (let i = 0; i < places; i++) {
				editor.select(Selection.fromPositions(new Position(1 + i * Math.floor(this.lines / places), 1)));
				for (const key of 'let x = f(1);\n') {
					editor.type(key);
				}
			}
			keep(editor.show());
		}],
		['closed', () => {
			const model = this.model!;
			let tokens = 0;
			for (let line = 1; line <= model.getLineCount(); line++) {
				tokens += model.tokenization.getLineTokens(line).getCount();
			}
			this.results.set('lines', model.getLineCount());
			this.results.set('characters', model.getValueLength());
			this.results.set('tokens', tokens);
			this.results.set('models with all tokens', model.tokenization.backgroundTokenizationState === BackgroundTokenizationState.Completed ? 1 : 0);
			this.results.set('brackets', model.bracketPairs.getBracketPairsInRange(model.getFullModelRange()).toArray().length);
			this.editor!.cursors.dispose();
			model.dispose();
			this.editor = this.model = this.store = null;
		}],
	];
}

/** Gives the bytes in use after each step, and what all models hold together. */
async function measure(lines: number, comment: string, models: number): Promise<{ bytes: [string, number][]; results: [string, number][] }> {
	const before = await settle();
	const language = new Language();
	const works = Array.from({ length: models }, () => new Work(language, lines, comment));
	const bytes: [string, number][] = [];
	for (const [index, [label]] of works[0].steps.entries()) {
		for (const work of works) {
			work.steps[index][1]();
		}
		if (label === 'closed') {
			language.close();
		}
		const now = label === 'closed' ? await settle() : await collect();
		bytes.push([label, now - before]);
	}
	const sum = (name: string) => works.reduce((sum, work) => sum + work.results.get(name)!, 0);
	return { bytes, results: [...works[0].results.keys()].map(name => [name, sum(name)]) };
}

const [lines, comment, models] = process.argv.slice(2);
await measure(1000, comment, 1);
const { bytes, results } = await measure(Number(lines), comment, Number(models));
// Only now, because what the first line needs to be printed would count too.
for (const [label, value] of bytes) {
	console.log(`${label}\t${value}`);
}
for (const [name, value] of results) {
	check(name, value);
}
