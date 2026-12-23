import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { ContiguousMultilineTokens } from '../../upstream/src/vs/editor/common/tokens/contiguousMultilineTokens.js';
import { ContiguousMultilineTokensBuilder } from '../../upstream/src/vs/editor/common/tokens/contiguousMultilineTokensBuilder.js';
import { SparseMultilineTokens } from '../../upstream/src/vs/editor/common/tokens/sparseMultilineTokens.js';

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
