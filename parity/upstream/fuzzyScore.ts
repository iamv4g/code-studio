import { anyScore, createMatches, FuzzyScore, fuzzyScore as score, fuzzyScoreGracefulAggressive } from '../../upstream/src/vs/base/common/filters.js';

export function fuzzyScore(input: { pattern: string; patternStart: number; words: string[]; wordStart: number; firstMatchCanBeWeak: boolean; boostFullMatch: boolean }): unknown {
	const { pattern, patternStart, wordStart } = input;
	const low = pattern.toLowerCase();
	const describe = (match: FuzzyScore | undefined) => match && [
		match[0],
		match.slice(2).reverse().map(position => position + match[1]),
		createMatches(match).map(({ start, end }) => [start, end]),
	];
	return input.words.map(word => {
		const wordLow = word.toLowerCase();
		const plain = score(pattern, low, patternStart, word, wordLow, wordStart, input);
		const graceful = fuzzyScoreGracefulAggressive(pattern, low, patternStart, word, wordLow, wordStart, input);
		const any = anyScore(pattern, low, patternStart, word, wordLow, wordStart);
		return [plain?.[0], describe(plain), graceful?.[0], describe(graceful), describe(any)].map(value => value ?? null);
	});
}
