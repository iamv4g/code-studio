import { buildReplaceStringWithCasePreserved } from '../../upstream/src/vs/base/common/search.js';
import { parseReplaceString, ReplacePattern } from '../../upstream/src/vs/editor/contrib/find/browser/replacePattern.js';

interface Input {
	readonly replacement: string;
	readonly matches: (string | null)[] | null;
	readonly preserveCase: boolean;
}

/**
 * Upstream changes the case of a match for each code unit alone, and gives a small sigma its form at the end of a word
 * only when it changes the whole text. Here such letters are others for it, with one unit and one form of each case.
 * So are characters without case that have two units.
 */
const others: [letter: string, other: string][] = [['𐐀', 'Ա'], ['𐐨', 'ա'], ['𐐁', 'Բ'], ['𐐩', 'բ'], ['ς', 'գ'], ['😀', 'あ']];

function toOthers(text: string, seen = text): string {
	// `İ` gets longer.
	const lowerCase = seen.replaceAll('İ', 'I').toLowerCase();
	text = text.replace(/Σ/g, (sigma, offset) => lowerCase[offset] === 'ς' ? 'Գ' : sigma);
	return others.reduce((result, [letter, other]) => result.replaceAll(letter, other), text);
}

function fromOthers(text: string): string {
	return others.reduce((result, [letter, other]) => result.replaceAll(other, letter), text.replaceAll('Գ', 'Σ'));
}

/** Upstream does not see the `\` behind a `$` that means nothing. */
function correctDollars(replacement: string): string {
	return replacement.replace(/\\[^]|\$\$|\$(?=\\)/g, match => match === '$' ? '$$' : match);
}

/** What a letter has beside it in the replacement: a soft hyphen counts as nothing there. */
function withoutSigns(replacement: string): string {
	return replacement.replace(/\\([^])/g, (match, sign) => 'uUlL'.includes(sign) ? '\xad\xad' : '\\nt'.includes(sign) ? '  ' : match);
}

export function replacePattern({ replacement, matches, preserveCase }: Input): unknown {
	const groups = matches?.map(match => match === null ? undefined! : toOthers(match)) ?? null;
	const corrected = correctDollars(replacement);
	const parsed = parseReplaceString(toOthers(corrected, withoutSigns(corrected)));
	const plain = ReplacePattern.fromStaticValue(toOthers(replacement));
	return [
		parsed.hasReplacementPatterns,
		fromOthers(parsed.buildReplaceString(groups, preserveCase)),
		plain.hasReplacementPatterns,
		fromOthers(plain.buildReplaceString(groups, preserveCase)),
		fromOthers(buildReplaceStringWithCasePreserved(groups, toOthers(replacement))),
	];
}
