import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { LineRange } from '../../upstream/src/vs/editor/common/core/ranges/lineRange.js';
import { EncodedTokenizationResult, ILanguageIdCodec, IState, ITokenizationSupport } from '../../upstream/src/vs/editor/common/languages.js';
import { ITextModel } from '../../upstream/src/vs/editor/common/model.js';
import { TokenizerWithStateStoreAndTextModel } from '../../upstream/src/vs/editor/common/model/textModelTokens.js';
import { ContiguousMultilineTokensBuilder } from '../../upstream/src/vs/editor/common/tokens/contiguousMultilineTokensBuilder.js';
import { ContiguousTokensStore } from '../../upstream/src/vs/editor/common/tokens/contiguousTokensStore.js';
import { check, measure } from './measure.js';

class State implements IState {
	constructor(readonly value: number) { }
	clone(): IState { return new State(this.value); }
	equals(other: IState): boolean { return other instanceof State && other.value === this.value; }
}

const template = new Uint32Array(Array.from({ length: 8 }, (_, i) => [5 * i, 1 | (1 + i) << 15 | 2 << 24]).flat());
const support: ITokenizationSupport = {
	getInitialState: () => new State(0),
	tokenize: undefined!,
	tokenizeEncoded: (_line, _hasEOL, state) => new EncodedTokenizationResult(template.slice(), [], state),
};
const codec: ILanguageIdCodec = { encodeLanguageId: id => Number(id.substring(1)), decodeLanguageId: id => `l${id}` };

for (const lines of [100, 10000, 100000]) {
	const text = 'x'.repeat(40);
	let lineCount = lines;
	const model = {
		getLanguageId: () => 'l1',
		getLineCount: () => lineCount,
		getLineContent: () => text,
		getLineLength: () => 40,
	} as unknown as ITextModel;
	let tokenizer: TokenizerWithStateStoreAndTextModel;
	let store: ContiguousTokensStore;
	const reset = () => {
		lineCount = lines;
		tokenizer = new TokenizerWithStateStoreAndTextModel(lines, support, model, codec);
		store = new ContiguousTokensStore(codec);
	};
	const tokenize = (line: number) => {
		const builder = new ContiguousMultilineTokensBuilder();
		tokenizer.updateTokensUntilLine(builder, line);
		return store.setMultilineTokens(builder.finalize(), model).changes.length;
	};
	const edit = (range: Range, eolCount: number, length: number) => {
		store.acceptEdit(range, eolCount, length);
		tokenizer.store.acceptChange(new LineRange(range.startLineNumber, range.endLineNumber + 1), eolCount + 1);
		lineCount += eolCount - (range.endLineNumber - range.startLineNumber);
	};
	const breakAndJoin = (line: number) => {
		edit(new Range(line, 13, line, 13), 1, 0);
		tokenize(line + 1);
		edit(new Range(line, 13, line + 1, 1), 0, 0);
		tokenize(line);
	};

	const name = `${lines} lines`;
	measure(`${name}: tokenize from the start, for each line`, lines, () => {
		reset();
		tokenize(lines);
	});
	reset();
	tokenize(lines);
	const middle = lines / 2;
	measure(`${name}: type and delete a character`, 200, () => {
		for (let i = 0; i < 100; i++) {
			edit(new Range(middle, 13, middle, 13), 0, 1);
			tokenize(middle);
			edit(new Range(middle, 13, middle, 14), 0, 0);
			tokenize(middle);
		}
	});
	measure(`${name}: break and join a line`, 20, () => {
		for (let i = 0; i < 10; i++) {
			breakAndJoin(middle);
		}
	});
	measure(`${name}: break and join a line, near the start and the end in turn`, 20, () => {
		for (let i = 0; i < 5; i++) {
			breakAndJoin(2);
			breakAndJoin(lines - 2);
		}
	});
	const places = Math.min(1000, lines / 2);
	const distance = lines / places;
	measure(`${name}: type and delete in ${places} places`, 2 * places, () => {
		for (let i = places - 1; i >= 0; i--) {
			edit(new Range(1 + i * distance, 13, 1 + i * distance, 13), 0, 1);
		}
		tokenize(lineCount);
		for (let i = places - 1; i >= 0; i--) {
			edit(new Range(1 + i * distance, 13, 1 + i * distance, 14), 0, 0);
		}
		tokenize(lineCount);
	});
	measure(`${name}: break and join in ${places} places`, 2 * places, () => {
		for (let i = places - 1; i >= 0; i--) {
			edit(new Range(1 + i * distance, 13, 1 + i * distance, 13), 1, 0);
		}
		tokenize(lineCount);
		for (let i = places - 1; i >= 0; i--) {
			const line = 1 + i * (distance + 1);
			edit(new Range(line, 13, line + 1, 1), 0, 0);
		}
		tokenize(lineCount);
	});

	let sum = 0;
	for (let line = 0; line < lines + 2; line++) {
		const tokens = store!.getTokens('l1', line, text);
		sum = (sum * 31 + tokens.getCount() + tokens.getForeground(tokens.getCount() - 1)) % 1000003;
	}
	check(name, `${sum} ${lineCount} ${tokenizer!.store.allStatesValid()}`);
}
