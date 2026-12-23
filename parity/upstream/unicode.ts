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
	locales: string[];
}

export function unicode({ units, offset, column, visibleColumn, tabSize, block, locales }: Input): unknown {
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
		ambiguous.getConfusableCodePoints().size,
		strings.AmbiguousCharacters.getLocales()[offset + tabSize - 1] ?? null,
		runBlock(block, ambiguous),
	];
}

function runBlock(start: number, ambiguous: strings.AmbiguousCharacters): unknown[] {
	const result: unknown[] = [];
	let last = '';
	for (let x = start; x < start + 64; x++) {
		const properties = [
			strings.getGraphemeBreakType(x),
			strings.isFullWidthCharacter(x) ? 1 : 0,
			strings.isEmojiImprecise(x) ? 1 : 0,
			strings.InvisibleCharacters.isInvisibleCharacter(x) ? 1 : 0,
			strings.containsRTL(String.fromCodePoint(x)) ? 1 : 0,
			ambiguous.isAmbiguous(x) ? 1 : 0,
			ambiguous.getPrimaryConfusable(x) ?? -1,
		].join(',');
		if (properties !== last) {
			result.push([x, properties]);
			last = properties;
		}
	}
	return result;
}
