import { errorHandler, setUnexpectedErrorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { countEOL } from '../../upstream/src/vs/editor/common/core/misc/eolCounter.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { ILanguageIdCodec } from '../../upstream/src/vs/editor/common/languages.js';
import { ITextModel } from '../../upstream/src/vs/editor/common/model.js';
import { ContiguousMultilineTokens } from '../../upstream/src/vs/editor/common/tokens/contiguousMultilineTokens.js';
import { ContiguousMultilineTokensBuilder } from '../../upstream/src/vs/editor/common/tokens/contiguousMultilineTokensBuilder.js';
import { ContiguousTokensEditing, EMPTY_LINE_TOKENS } from '../../upstream/src/vs/editor/common/tokens/contiguousTokensEditing.js';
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

/**
 * Runs `run` with the same list for every line whose tokens are all deleted.
 *
 * Upstream returns a new empty list instead of `EMPTY_LINE_TOKENS` when the
 * tokens ended before the text. It does not recognize that list later, and the
 * port does, so that the comparison proves nothing for this one case: a test in
 * contiguous_tokens_store_test.dart has it. See port/notes/tokens.md.
 */
function withOneEmptyList<T>(run: () => T): T {
	const original = ContiguousTokensEditing.delete;
	ContiguousTokensEditing.delete = (lineTokens, fromChIndex, toChIndex) => {
		const result = original(lineTokens, fromChIndex, toChIndex);
		return result !== null && result !== EMPTY_LINE_TOKENS && result.byteLength === 0 ? EMPTY_LINE_TOKENS : result;
	};
	try {
		return run();
	} finally {
		ContiguousTokensEditing.delete = original;
	}
}

export function contiguousTokensStore({ steps }: { steps: StoreStep[] }): unknown {
	// Edits can leave a line with tokens that end before it, which is reported.
	let errors = 0;
	const previous = errorHandler.getUnexpectedErrorHandler();
	setUnexpectedErrorHandler(() => errors++);
	try {
		const states = withOneEmptyList(() => storeStates(steps));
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
