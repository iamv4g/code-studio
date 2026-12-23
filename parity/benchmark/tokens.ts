import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { ILanguageIdCodec } from '../../upstream/src/vs/editor/common/languages.js';
import { ContiguousMultilineTokensBuilder } from '../../upstream/src/vs/editor/common/tokens/contiguousMultilineTokensBuilder.js';
import { ContiguousTokensStore } from '../../upstream/src/vs/editor/common/tokens/contiguousTokensStore.js';
import { SparseMultilineTokens } from '../../upstream/src/vs/editor/common/tokens/sparseMultilineTokens.js';
import { SparseTokensStore } from '../../upstream/src/vs/editor/common/tokens/sparseTokensStore.js';
import { check, measure } from './measure.js';

const codec: ILanguageIdCodec = {
	encodeLanguageId: languageId => Number(languageId.substring(1)),
	decodeLanguageId: languageId => `l${languageId}`,
};

function lineTokens(line: number, seed: number): Uint32Array {
	return new Uint32Array(Array.from({ length: 8 }, (_, token) => [
		5 * token + 5,
		1 | (1 + (line + token * seed) % 20) << 15 | 2 << 24,
	]).flat());
}

function semanticTokens(lines: number): Uint32Array {
	return new Uint32Array(Array.from({ length: 3 * lines }, (_, i) => {
		const line = Math.floor(i / 3);
		const token = i % 3;
		return [line, 10 * token + 5, 10 * token + 10, 0x10 | (1 + (line + token) % 20) << 15];
	}).flat());
}

function measureLines(lines: number): void {
	const length = 40;
	const text = 'x'.repeat(length);
	let sum = 0;
	const add = (value: number) => { sum = (sum + value) % 1000003; };

	const tokens = [1, 2].map(seed => Array.from({ length: lines }, (_, line) => lineTokens(line, seed)));
	const store = new ContiguousTokensStore(codec);
	const setTokens = (all: Uint32Array[]) => {
		for (let line = 0; line < lines; line++) {
			add(store.setTokens('l1', line, length, all[line], true) ? 1 : 0);
		}
	};

	measure(`${lines} lines: set the tokens`, lines, i => setTokens(tokens[i % 2]));
	setTokens(tokens[0]);
	measure(`${lines} lines: get the tokens and read them`, lines, () => {
		for (let line = 0; line < lines; line++) {
			const lineTokens = store.getTokens('l1', line, text);
			const count = lineTokens.getCount();
			for (let i = 0; i < count; i++) {
				add(lineTokens.getEndOffset(i) + lineTokens.getForeground(i));
			}
		}
	});
	measure(`${lines} lines: find the token of each character`, 100 * length, () => {
		for (let line = 0; line < 100; line++) {
			const lineTokens = store.getTokens('l1', line, text);
			for (let i = 0; i < length; i++) {
				add(lineTokens.findTokenIndexAtOffset(i));
			}
		}
	});

	const middle = lines / 2;
	const before = new Range(middle, 13, middle, 13);
	const typed = new Range(middle, 13, middle, 14);
	const broken = new Range(middle, 13, middle + 1, 1);
	measure(`${lines} lines: type and delete a character`, 200, () => {
		for (let i = 0; i < 100; i++) {
			store.acceptEdit(before, 0, 1);
			store.acceptEdit(typed, 0, 0);
		}
	});
	measure(`${lines} lines: break and join a line`, 200, () => {
		for (let i = 0; i < 100; i++) {
			store.acceptEdit(before, 1, 0);
			store.acceptEdit(broken, 0, 0);
		}
	});

	measure(`${lines} lines: write the tokens and read them`, lines, () => {
		const builder = new ContiguousMultilineTokensBuilder();
		tokens[0].forEach((lineTokens, line) => builder.add(line + 1, lineTokens));
		add(ContiguousMultilineTokensBuilder.deserialize(builder.serialize())[0].endLineNumber);
	});

	const sparse = new SparseTokensStore(codec);
	sparse.set([SparseMultilineTokens.create(1, semanticTokens(lines))], true);
	const contiguous = Array.from({ length: lines }, (_, line) => store.getTokens('l1', line, text));
	measure(`${lines} lines: add the semantic tokens`, lines, () => {
		for (let line = 0; line < lines; line++) {
			add(sparse.addSparseTokens(line + 1, contiguous[line]).getCount());
		}
	});
	measure(`${lines} lines: type among semantic tokens`, 2 * lines, () => {
		sparse.acceptEdit(before, 0, 1, 1, 0x78);
		sparse.acceptEdit(typed, 0, 0, 0, 0);
	});

	sum = 0;
	for (let line = 0; line < lines; line++) {
		const lineTokens = sparse.addSparseTokens(line + 1, store.getTokens('l1', line, text));
		for (let i = 0; i < lineTokens.getCount(); i++) {
			add(lineTokens.getEndOffset(i) * (i + 1) + lineTokens.getForeground(i));
		}
	}
	check(`${lines} lines`, sum);
}

measureLines(100);
measureLines(10000);
