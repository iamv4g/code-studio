import * as strings from '../../upstream/src/vs/base/common/strings.js';
import { CursorColumns } from '../../upstream/src/vs/editor/common/core/cursorColumns.js';
import { normalizeIndentation } from '../../upstream/src/vs/editor/common/core/misc/indentation.js';

interface Input {
	units: number[];
	offset: number;
	column: number;
	visibleColumn: number;
	tabSize: number;
	block: number;
	table: boolean;
	all: boolean;
	locales: string[];
}

export function unicode({ units, offset, column, visibleColumn, tabSize, block, table, all, locales }: Input): unknown {
	const text = String.fromCharCode(...units);
	const forwards = new strings.GraphemeIterator(text);
	const next: number[] = [];
	while (!forwards.eol()) {
		next.push(forwards.nextGraphemeLength());
	}
	const backwards = new strings.GraphemeIterator(text, text.length);
	const previous: number[] = [];
	while (backwards.offset > 0) {
		previous.push(backwards.prevGraphemeLength());
	}
	const ambiguous = strings.AmbiguousCharacters.getInstance(locales);
	const normalized = normalizeIndentation(text, tabSize, offset % 2 === 0);
	return [
		next,
		previous,
		strings.nextCharLength(text, offset),
		strings.prevCharLength(text, offset),
		strings.getCharContainingOffset(text, offset),
		strings.getLeftDeleteOffset(offset, text),
		strings.containsRTL(text),
		ambiguous.containsAmbiguousCharacter(text),
		strings.InvisibleCharacters.containsInvisibleCharacter(text),
		CursorColumns.visibleColumnFromColumn(text, column, tabSize),
		CursorColumns.toStatusbarColumn(text, column, tabSize),
		CursorColumns.columnFromVisibleColumn(text, visibleColumn, tabSize),
		CursorColumns.nextRenderTabStop(visibleColumn, tabSize),
		CursorColumns.nextIndentTabStop(visibleColumn, tabSize),
		CursorColumns.prevRenderTabStop(visibleColumn, tabSize),
		CursorColumns.prevIndentTabStop(visibleColumn, tabSize),
		Array.from({ length: normalized.length }, (_, i) => normalized.charCodeAt(i)),
		...(table ? [hash(0, [...ambiguous.getConfusableCodePoints()].flatMap(x => [x, ambiguous.getPrimaryConfusable(x)!]))] : []),
		strings.AmbiguousCharacters.getLocales()[offset + tabSize - 1] ?? null,
		runBlock(block, ambiguous),
		...(all ? [hashAll(ambiguous)] : []),
	];
}

function hash(start: number, values: number[]): number {
	return values.reduce((hash, value) => (hash * 31 + value + 1) % 2147483647, start);
}

function hashAll(ambiguous: strings.AmbiguousCharacters): number {
	let result = 0;
	for (let x = 0; x < 0x110000; x++) {
		result = hash(result, properties(x, ambiguous));
	}
	return result;
}

function properties(x: number, ambiguous: strings.AmbiguousCharacters): number[] {
	return [
		strings.getGraphemeBreakType(x),
		strings.isFullWidthCharacter(x) ? 1 : 0,
		strings.isEmojiImprecise(x) ? 1 : 0,
		strings.InvisibleCharacters.isInvisibleCharacter(x) ? 1 : 0,
		strings.containsRTL(String.fromCodePoint(x)) ? 1 : 0,
		ambiguous.isAmbiguous(x) ? 1 : 0,
		ambiguous.getPrimaryConfusable(x) ?? -1,
	];
}

function runBlock(start: number, ambiguous: strings.AmbiguousCharacters): unknown[] {
	const result: unknown[] = [];
	let last = '';
	for (let x = start; x < start + 64; x++) {
		const current = properties(x, ambiguous).join(',');
		if (current !== last) {
			result.push([x, current]);
			last = current;
		}
	}
	return result;
}
