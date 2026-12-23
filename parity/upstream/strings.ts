import * as strings from '../../upstream/src/vs/base/common/strings.js';

interface Input {
	a: string;
	b: string;
	parts: number[];
	needle: string;
	indented: string;
	range: number[];
	code: number;
	args: string[];
	pattern: string;
	options: boolean[];
}

export function stringsScenario(input: Input): unknown {
	const { a, b, needle, indented, code } = input;
	const [aStart, aEnd, bStart, bEnd] = input.parts;
	const [start, end] = input.range;
	return [
		strings.isFalsyOrWhitespace(a),
		strings.isFalsyOrWhitespace(indented),
		strings.format(a + b, ...input.args),
		strings.htmlAttributeEncodeValue(a),
		strings.escape(a),
		strings.escapeRegExpCharacters(a),
		strings.trim(a, needle),
		strings.ltrim(b, needle),
		strings.rtrim(b, needle),
		strings.trim(indented),
		strings.splitLines(a),
		strings.firstNonWhitespaceIndex(indented),
		strings.lastNonWhitespaceIndex(indented),
		strings.lastNonWhitespaceIndex(indented, start),
		strings.getLeadingWhitespace(indented),
		strings.getLeadingWhitespace(indented, start, end),
		strings.compare(a, b),
		strings.compareIgnoreCase(a, b),
		strings.compareSubstringIgnoreCase(a, b, aStart, aEnd, bStart, bEnd),
		strings.equalsIgnoreCase(a, b),
		strings.equals(a, b),
		strings.equals(a, b, true),
		strings.equals(undefined, b, true),
		strings.equals(undefined, undefined),
		strings.startsWithIgnoreCase(b, a),
		strings.endsWithIgnoreCase(b, a),
		strings.commonPrefixLength(a, b),
		strings.commonSuffixLength(a, b),
		strings.isAsciiDigit(code),
		strings.isLowerAsciiLetter(code),
		strings.isUpperAsciiLetter(code),
		strings.isHighSurrogate(code),
		strings.isLowSurrogate(code),
		strings.singleLetterHash(code),
		strings.noBreakWhitespace,
		strings.isBasicASCII(a),
		strings.containsUnusualLineTerminators(a),
		strings.startsWithUTF8BOM(a),
		strings.containsUppercaseCharacter(a),
		strings.containsUppercaseCharacter(a, true),
		runRegExp(input.pattern, input.options, a),
	];
}

function runRegExp(pattern: string, options: boolean[], text: string): unknown {
	const [isRegex, matchCase, wholeWord, multiline, unicode] = options;
	try {
		const create = (global: boolean) => strings.createRegExp(pattern, isRegex, { matchCase, wholeWord, multiline, unicode, global });
		return [
			create(false).source,
			strings.regExpLeadsToEndlessLoop(create(false)),
			[...text.matchAll(create(true))].map(match => [match.index, match.index + match[0].length]),
		];
	} catch {
		return 'invalid';
	}
}
