import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { LineRange } from '../../upstream/src/vs/editor/common/core/ranges/lineRange.js';
import { OffsetRange } from '../../upstream/src/vs/editor/common/core/ranges/offsetRange.js';
import { EncodedTokenizationResult, ILanguageIdCodec, IState, ITokenizationSupport } from '../../upstream/src/vs/editor/common/languages.js';
import { ITextModel } from '../../upstream/src/vs/editor/common/model.js';
import { RangePriorityQueueImpl, TokenizerWithStateStoreAndTextModel, TrackingTokenizationStateStore } from '../../upstream/src/vs/editor/common/model/textModelTokens.js';
import { ContiguousMultilineTokensBuilder } from '../../upstream/src/vs/editor/common/tokens/contiguousMultilineTokensBuilder.js';
import { LineTokens } from '../../upstream/src/vs/editor/common/tokens/lineTokens.js';

type Numbers = [kind: number, start: number, length: number, newLength: number];

export function rangePriorityQueue(operations: Numbers[]): unknown {
	const queue = new RangePriorityQueueImpl();
	return operations.map(([kind, start, length, newLength]) => {
		const range = new OffsetRange(start, start + length);
		switch (kind) {
			case 0: queue.delete(start); break;
			// Upstream keeps an empty range, which the port has no use for.
			case 1: length && queue.addRange(range); break;
			case 2: queue.addRangeAndResize(range, newLength); break;
		}
		return [String(queue), queue.min];
	});
}

/** The state after a line: whether a comment is open, and how many there were. */
export class State implements IState {
	constructor(readonly isOpen: boolean, readonly count: number) { }
	clone() { return new State(this.isOpen, this.count); }
	equals(other: IState) { return other instanceof State && other.isOpen === this.isOpen && other.count === this.count; }
	toString() { return `${this.isOpen} ${this.count}`; }
}

export function tokenizationStates({ lineCount, operations }: { lineCount: number; operations: Numbers[] }): unknown {
	const store = new TrackingTokenizationStateStore<State>(lineCount);
	return operations.map(([kind, start, length, newLength]) => {
		const line = Math.min(start, lineCount);
		length = Math.min(length, lineCount + 1 - line);
		let result: unknown = null;
		switch (kind) {
			case 0:
				store.acceptChange(new LineRange(line, line + length), newLength);
				lineCount += newLength - length;
				break;
			case 1: store.invalidateEndStateRange(new LineRange(line, line + length)); break;
			// Also lines after the first invalid one, as a tokenizer of another thread
			case 2: result = store.setEndState(line, new State(length % 2 === 0, 0)); break;
			default: {
				const next = store.getFirstInvalidEndStateLineNumber();
				result = next && store.setEndState(next, new State(newLength % 2 === 0, 0));
			}
		}
		return [
			result, store.getFirstInvalidEndStateLineNumber(), store.getFirstInvalidEndStateLineNumberOrMax(), store.allStatesValid(),
			Array.from({ length: lineCount + 2 }, (_, i) => store.getEndState(i + 1)?.isOpen ?? null),
		];
	});
}

/**
 * Knows the comments between two signs, and fails for a line with `!`. A comment is of the language
 * `inner`, all else of `outer`.
 */
export function commentTokenizer(log: unknown[], outer = 1, inner = 1): ITokenizationSupport {
	const metadata = (isOpen: boolean) => isOpen ? 1 << 8 | inner : outer;
	return {
		getInitialState: () => new State(false, 0),
		tokenize: undefined!,
		tokenizeEncoded: (line, hasEOL, state) => {
			log.push([line, hasEOL, String(state)]);
			if (line.includes('!')) {
				throw new Error('!');
			}
			let { isOpen, count } = state as State;
			const tokens = [0, metadata(isOpen)];
			for (let i = 0; i < line.length; i++) {
				if (line[i] === (isOpen ? ')' : '(')) {
					isOpen = !isOpen;
					count = (count + 1) % 4;
					tokens.push(i, metadata(isOpen));
				}
			}
			return new EncodedTokenizationResult(new Uint32Array(tokens), [], new State(isOpen, count));
		},
	};
}

export const showTokens = (tokens: LineTokens) => Array.from({ length: tokens.getCount() }, (_, i) => `${tokens.getEndOffset(i)} ${tokens.getMetadata(i)}`);

interface Input {
	lines: string[];
	operations: [kind: number, line: number, count: number, texts: string[]][];
}

export function textModelTokens({ lines, operations }: Input): unknown {
	const log: unknown[] = [];
	const model = {
		getLanguageId: () => 'l7',
		getLineCount: () => lines.length,
		getLineContent: (line: number) => lines[line - 1],
		getLineLength: (line: number) => lines[line - 1].length,
		getLineFirstNonWhitespaceColumn: (line: number) => lines[line - 1].search(/[^ ]/) + 1,
	} as unknown as ITextModel;
	const codec: ILanguageIdCodec = { encodeLanguageId: id => Number(id.substring(1)), decodeLanguageId: id => `l${id}` };
	const tokenizer = new TokenizerWithStateStoreAndTextModel(lines.length, commentTokenizer(log), model, codec);
	const previous = errorHandler.getUnexpectedErrorHandler();
	errorHandler.setUnexpectedErrorHandler(() => log.push('unexpected'));
	try {
		return operations.map(([kind, start, count, texts]) => {
			const line = Math.min(start, lines.length);
			const last = Math.min(line + count, lines.length);
			const builder = new ContiguousMultilineTokensBuilder();
			let result: unknown = null;
			switch (kind) {
				case 0:
					lines.splice(line - 1, last - line + 1, ...texts);
					tokenizer.store.acceptChange(new LineRange(line, last + 1), texts.length);
					break;
				case 1: tokenizer.updateTokensUntilLine(builder, line); break;
				case 2:
				case 3: result = tokenizer.tokenizeHeuristically(builder, line, last).heuristicTokens; break;
				case 4: result = tokenizer.getTokenTypeIfInsertingCharacter(new Position(line, 1 + Math.min(count, lines[line - 1].length)), texts[0]); break;
				case 5: result = tokenizer.tokenizeLinesAt(line, texts)?.map(showTokens) ?? null; break;
			}
			return [
				result, log.splice(0),
				builder.finalize().map(({ startLineNumber, endLineNumber }, i, all) => [startLineNumber, endLineNumber, Array.from({ length: endLineNumber - startLineNumber + 1 }, (_, j) => [...all[i].getLineTokens(startLineNumber + j) as Uint32Array])]),
				lines.map((_, i) => [String(tokenizer.getStartState(i + 1)), tokenizer.hasAccurateTokensForLine(i + 1), tokenizer.isCheapToTokenize(i + 1)]),
			];
		});
	} finally {
		errorHandler.setUnexpectedErrorHandler(previous);
	}
}
