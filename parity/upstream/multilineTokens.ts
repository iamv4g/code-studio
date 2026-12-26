import { errorHandler, setUnexpectedErrorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { countEOL } from '../../upstream/src/vs/editor/common/core/misc/eolCounter.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { ILanguageIdCodec } from '../../upstream/src/vs/editor/common/languages.js';
import { ITextModel } from '../../upstream/src/vs/editor/common/model.js';
import { ContiguousMultilineTokens } from '../../upstream/src/vs/editor/common/tokens/contiguousMultilineTokens.js';
import { ContiguousMultilineTokensBuilder } from '../../upstream/src/vs/editor/common/tokens/contiguousMultilineTokensBuilder.js';
import { ContiguousTokensStore } from '../../upstream/src/vs/editor/common/tokens/contiguousTokensStore.js';
import { LineTokens } from '../../upstream/src/vs/editor/common/tokens/lineTokens.js';
import { SparseMultilineTokens } from '../../upstream/src/vs/editor/common/tokens/sparseMultilineTokens.js';
import { SparseTokensStore } from '../../upstream/src/vs/editor/common/tokens/sparseTokensStore.js';

type Operation = [kind: number, place: number, startLineNumber: number, startColumn: number, endLineNumber: number, endColumn: number, text: string];

function contiguousState(tokens: ContiguousMultilineTokens): unknown[] {
	const result: unknown[] = [tokens.startLineNumber, tokens.endLineNumber, tokens.getLineRange().toString()];
	for (let lineNumber = tokens.startLineNumber; lineNumber <= tokens.endLineNumber; lineNumber++) {
		const line = tokens.getLineTokens(lineNumber);
		result.push(line && [...new Uint32Array(line)]);
	}
	return result;
}

/** Keeps a column in its line, as the text model does. */
function validColumn(tokens: ContiguousMultilineTokens, lineNumber: number, column: number): number {
	const line = tokens.startLineNumber <= lineNumber && lineNumber <= tokens.endLineNumber ? tokens.getLineTokens(lineNumber) : null;
	return line ? Math.min(column, (new Uint32Array(line).at(-2) ?? 0) + 1) : column;
}

export function contiguousTokens({ lines, operations }: { lines: [number, number[]][]; operations: Operation[] }): unknown {
	const builder = new ContiguousMultilineTokensBuilder();
	for (const [lineNumber, tokens] of lines) {
		builder.add(lineNumber, new Uint32Array(tokens));
	}
	const bytes = builder.serialize();
	const blocks = ContiguousMultilineTokensBuilder.deserialize(bytes);
	const result: unknown[] = [[...bytes], builder.finalize().map(contiguousState), blocks.map(contiguousState)];
	for (const [, , startLineNumber, startColumn, endLineNumber, endColumn, text] of operations) {
		for (const block of blocks) {
			block.applyEdit(new Range(startLineNumber, validColumn(block, startLineNumber, startColumn), endLineNumber, validColumn(block, endLineNumber, endColumn)), text);
			result.push(contiguousState(block));
		}
	}
	return result;
}

function sparseState(tokens: SparseMultilineTokens): unknown[] {
	const lines: unknown[] = [];
	for (let lineNumber = -1; lineNumber < 14; lineNumber++) {
		const line = tokens.getLineTokens(lineNumber);
		lines.push(line && Array.from({ length: line.getCount() }, (_, i) => `${line.getStartCharacter(i)} ${line.getEndCharacter(i)} ${line.getMetadata(i)}`));
	}
	const range = tokens.getRange();
	return [tokens.toString(), tokens.startLineNumber, tokens.endLineNumber, tokens.isEmpty(), range && range.toString(), lines];
}

export function sparseTokens({ startLineNumber, tokens, operations }: { startLineNumber: number; tokens: number[]; operations: Operation[] }): unknown {
	const pieces = [SparseMultilineTokens.create(startLineNumber, new Uint32Array(tokens))];
	const result: unknown[] = [sparseState(pieces[0])];
	for (const [kind, place, startLineNumber, startColumn, endLineNumber, endColumn, text] of operations) {
		const range = new Range(startLineNumber, startColumn, endLineNumber, endColumn);
		const index = place % pieces.length;
		if (kind === 0) {
			pieces[index].removeTokens(range);
		} else if (kind === 1) {
			pieces.splice(index, 1, ...pieces[index].split(range));
		} else {
			for (const piece of pieces) {
				piece.applyEdit(range, text);
			}
		}
		result.push(pieces.map(sparseState));
	}
	return result;
}

const codec: ILanguageIdCodec = {
	encodeLanguageId: languageId => Number(languageId.substring(1)),
	decodeLanguageId: languageId => `l${languageId}`,
};

function tokensOf(tokens: LineTokens): number[] {
	const result: number[] = [];
	for (let i = 0; i < tokens.getCount(); i++) {
		result.push(tokens.getEndOffset(i), tokens.getMetadata(i));
	}
	return result;
}

export function sparseTokensStore({ line: numbers, operations }: { line: number[]; operations: [Operation, [number, number[]][], number][] }): unknown {
	const line = new LineTokens(new Uint32Array(numbers), 'a'.repeat(numbers.at(-2)!), codec);
	const store = new SparseTokensStore(codec);
	return operations.map(([[kind, , startLineNumber, startColumn, endLineNumber, endColumn, text], pieces, isComplete]) => {
		const range = new Range(startLineNumber, startColumn, endLineNumber, endColumn);
		const tokens = pieces.map(([start, tokens]) => SparseMultilineTokens.create(start, new Uint32Array(tokens)));
		let changed: string | null = null;
		if (kind === 0) {
			store.set(tokens, isComplete === 1);
		} else if (kind < 3) {
			changed = store.setPartial(range, tokens).toString();
		} else {
			const [eolCount, firstLineLength, lastLineLength] = countEOL(text);
			store.acceptEdit(range, eolCount, firstLineLength, lastLineLength, text.length > 0 ? text.charCodeAt(0) : 0);
		}
		return [changed, store.isEmpty(), store.isComplete(), ...Array.from({ length: 12 }, (_, i) => tokensOf(store.addSparseTokens(i + 1, line)))];
	});
}

type StoreStep =
	| ['set', lengths: number[], line: number, tokens: number[] | null]
	| ['multi', lengths: number[], blocks: [number, number[][]][]]
	| ['edit', lengths: number[], range: [number, number, number, number], eolCount: number, firstLineLength: number];

export function contiguousTokensStore({ steps }: { steps: StoreStep[] }): unknown {
	// Edits can leave a line with tokens that end before it, which is reported.
	let errors = 0;
	const previous = errorHandler.getUnexpectedErrorHandler();
	setUnexpectedErrorHandler(() => errors++);
	try {
		const states = storeStates(steps);
		return [states, errors];
	} finally {
		setUnexpectedErrorHandler(previous);
	}
}

function storeStates(steps: StoreStep[]): unknown[] {
	const store = new ContiguousTokensStore(codec);
	return steps.map(step => {
		const lengths = step[1];
		let result: unknown = null;
		if (step[0] === 'set') {
			result = store.setTokens('l1', step[2], lengths[step[2]], step[3] && new Uint32Array(step[3]), true);
		} else if (step[0] === 'multi') {
			const model = { getLanguageId: () => 'l1', getLineLength: (lineNumber: number) => lengths[lineNumber - 1] } as unknown as ITextModel;
			const blocks = step[2].map(([start, lines]) => new ContiguousMultilineTokens(start, lines.map(line => new Uint32Array(line))));
			result = store.setMultilineTokens(blocks, model).changes.map(change => [change.fromLineNumber, change.toLineNumber]);
		} else {
			store.acceptEdit(new Range(...step[2]), step[3], step[4]);
		}
		return [result, store.hasTokens, ...lengths.map((length, i) => tokensOf(store.getTokens('l1', i, 'a'.repeat(length))))];
	});
}

type LongRunStep =
	| [line: number, length: number, times: number, firstCount: number, growth: number, metadata: number, languageId: number]
	| [range: [number, number, number, number], eolCount: number, firstLineLength: number, lengths: number[]];

export function contiguousTokensLongRun({ lines, readEvery, steps }: { lines: number; readEvery: number; steps: LongRunStep[] }): unknown {
	const store = new ContiguousTokensStore(codec);
	let lengths = new Array<number>(lines).fill(0);
	const previous = errorHandler.getUnexpectedErrorHandler();
	setUnexpectedErrorHandler(() => { });
	let language = 'l1';
	const get = (line: number) => tokensOf(store.getTokens(language, line, 'a'.repeat(lengths[line])));
	try {
		const result: unknown[] = steps.map((step, index) => {
			let changes = 0;
			if (step.length === 7) {
				const [line, length, times, firstCount, growth, metadata, languageId] = step;
				lengths[line] = length;
				language = `l${languageId}`;
				for (let time = 0; time < times; time++) {
					const count = firstCount + growth * (time % 4);
					const tokens = Array.from({ length: count }, (_, i) => [Math.floor(length * (i + 1) / count), metadata + ((i + 1 + time - Math.floor(time / 3)) % 5 << 8)]);
					if (store.setTokens(language, line, length, count === 0 ? null : new Uint32Array(tokens.flat()), true)) {
						changes++;
					}
				}
			} else {
				const [range, eolCount, firstLineLength, newLengths] = step;
				store.acceptEdit(new Range(...range), eolCount, firstLineLength);
				lengths = [...newLengths];
			}
			if (index % readEvery > 0) {
				return changes;
			}
			let sum = 0;
			for (let line = 0; line < lengths.length; line++) {
				for (const number of get(line)) {
					sum = (sum * 31 + number) % 1000003;
				}
			}
			return [changes, sum];
		});
		// The last one says that the tokens which the port gave out did not change.
		return [...result, ...lengths.map((_, line) => get(line)), true];
	} finally {
		setUnexpectedErrorHandler(previous);
	}
}
