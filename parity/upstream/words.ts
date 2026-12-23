import { WordCharacterClassifier } from '../../upstream/src/vs/editor/common/core/wordCharacterClassifier.js';
import { DEFAULT_WORD_REGEXP, getWordAtText, IWordAtPosition, USUAL_WORD_SEPARATORS } from '../../upstream/src/vs/editor/common/core/wordHelper.js';

interface Input {
	text: string;
	column: number;
	textOffset: number;
	definition: number;
	maxLen: number;
	windowSize: number;
	separators: number;
	locales: string[];
	offset: number;
	charCode: number;
}

const definitions = [
	DEFAULT_WORD_REGEXP,
	/\w+/g,
	/[a-f]+/i,
	/\S+/,
	/^\w+/m,
	/(foo|\d+)\s?/g,
	/[^\s\w]|\p{L}+/u,
	/\w{2}/g,
	/"[^"]*"|\S{2}/g,
];

const separators = [USUAL_WORD_SEPARATORS, '', ' .', 'ab\u6f22', '\t-😀'];

/** Stands for `Intl.Segmenter`, whose words Dart cannot know. */
class Segmenter {
	segment(line: string): unknown[] {
		return [...line.matchAll(/\w+|\W+/g)].map(match => ({ segment: match[0], index: match.index, isWordLike: /^\w/.test(match[0]) }));
	}
}

export function words(input: Input): unknown {
	const { text, column, offset } = input;
	const describe = (word: IWordAtPosition | null) => word && [word.word, word.startColumn, word.endColumn];
	const word = getWordAtText(column, definitions[input.definition], text, input.textOffset, { maxLen: input.maxLen, windowSize: input.windowSize, timeBudget: 1000000 });
	const standard = getWordAtText(column, DEFAULT_WORD_REGEXP, text, 0, { maxLen: 1000, windowSize: 15, timeBudget: 1000000 });

	const original = Intl.Segmenter;
	Object.assign(Intl, { Segmenter });
	try {
		const classifier = new WordCharacterClassifier(separators[input.separators], input.locales);
		const previous = classifier.findPrevIntlWordBeforeOrAtOffset(text, offset);
		const next = classifier.findNextIntlWordAtOrAfterOffset(text, offset);
		return [
			describe(word),
			describe(standard),
			Array.from({ length: text.length }, (_, i) => classifier.get(text.charCodeAt(i))),
			classifier.get(input.charCode),
			previous && [previous.segment, previous.index],
			next && [next.segment, next.index],
			classifier.intlSegmenterLocales,
			USUAL_WORD_SEPARATORS,
		];
	} finally {
		Object.assign(Intl, { Segmenter: original });
	}
}
