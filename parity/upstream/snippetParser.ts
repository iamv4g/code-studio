import { Choice, FormatString, Marker, Placeholder, SnippetParser, Text, TextmateSnippet, Transform, Variable } from '../../upstream/src/vs/editor/contrib/snippet/browser/snippetParser.js';

interface Input {
	readonly template: string;
	readonly insert: boolean;
	readonly enforce: boolean;
	readonly values: string[];
}

/** Upstream leaves out capitals before a digit or a sign, and letters without case beside others. */
const formats = FormatString.prototype as unknown as { _toKebabCase(value: string): string };
const toKebabCase = formats._toKebabCase;
formats._toKebabCase = function (value) {
	const result = toKebabCase.call(this, value);
	const lettersOf = (text: string) => text.toLowerCase().replace(/[^\p{L}0-9]+/gu, '');
	return lettersOf(result) === lettersOf(value) ? result : value
		.match(/\p{Lu}+(?=\p{Lu}\p{Ll})|\p{Lu}?\p{Ll}+[0-9]*|\p{Lu}+[0-9]*|[^\p{Lu}\p{Ll}\P{L}]+[0-9]*|[0-9]+/gu)!
		.map(word => word.toLowerCase()).join('-');
};

/** Upstream writes only two of the flags, and signs that end what they stand in. */
Transform.prototype.toTextmateString = function () {
	const source = this.regexp.source === '(?:)' ? '' : this.regexp.source;
	const format = this.children.map(part => part instanceof Text ? part.value.replace(/[\\/]/g, '\\$&') : part.toTextmateString()).join('');
	const { ignoreCase, global, multiline, dotAll, unicode, sticky } = this.regexp;
	const flags = [ignoreCase && 'i', global && 'g', multiline && 'm', dotAll && 's', unicode && 'u', sticky && 'y'];
	return `/${source}/${format}/${flags.filter(Boolean).join('')}`;
};

/** With the flag `y` an expression begins where it ended in the text before. */
const resolve = Transform.prototype.resolve;
Transform.prototype.resolve = function (value) {
	this.regexp.lastIndex = 0;
	return resolve.call(this, value);
};

/** A copy loses most of the flags. */
const clone = Transform.prototype.clone;
Transform.prototype.clone = function () {
	const copy = clone.call(this);
	copy.regexp = new RegExp(this.regexp);
	return copy;
};

const formatToText = FormatString.prototype.toTextmateString;
FormatString.prototype.toTextmateString = function () {
	return formatToText.call(new FormatString(
		this.index, this.shorthandName, this.ifValue && SnippetParser.escape(this.ifValue), this.elseValue && SnippetParser.escape(this.elseValue),
	));
};

function describe(marker: Marker): unknown {
	const children = marker.children.map(describe);
	if (marker instanceof Text) {
		return marker.value;
	} else if (marker instanceof Choice) {
		return { options: marker.options.map(option => option.value), length: marker.len() };
	} else if (marker instanceof Placeholder) {
		return [marker.index, marker.transform?.toTextmateString() ?? null, children];
	} else if (marker instanceof Variable) {
		return [marker.name, marker.transform?.toTextmateString() ?? null, children];
	}
	return children;
}

function describePlaces(snippet: TextmateSnippet): unknown {
	return snippet.placeholders.map(placeholder => {
		const start = snippet.offset(placeholder);
		return [
			placeholder.index, start, start + snippet.fullLen(placeholder), start,
			snippet.enclosingPlaceholders(placeholder).map(outer => outer.index),
		];
	});
}

export function snippetParser({ template, insert, enforce, values }: Input): unknown {
	const parser = new SnippetParser();
	const snippet = parser.parse(template, insert, enforce);
	const copy = parser.parse(template, insert, enforce);
	const result = [
		describe(snippet),
		snippet.toString(),
		describePlaces(snippet),
		snippet.toTextmateString(),
		SnippetParser.escape(template),
		SnippetParser.asInsertText(template),
		SnippetParser.guessNeedsClipboard(template),
		describe(snippet.rightMostDescendant),
		snippet.placeholders.flatMap(placeholder => placeholder.transform ? values.map(value => placeholder.transform!.resolve(value)) : []),
	];
	copy.resolveVariables({ resolve: ({ name }) => ({ FOO: values[0], Bar1: values[1], _x: values[2] } as Record<string, string>)[name] });
	return [...result, describe(copy), copy.toString(), describePlaces(copy)];
}
