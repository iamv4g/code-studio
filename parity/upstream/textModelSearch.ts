import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { DefaultEndOfLine, EndOfLinePreference, FindMatch, ITextBuffer } from '../../upstream/src/vs/editor/common/model.js';
import { PieceTreeTextBufferBuilder } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBufferBuilder.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { isMultilineRegexSource, SearchParams, TextModelSearch } from '../../upstream/src/vs/editor/common/model/textModelSearch.js';

interface Search {
	isRegex: boolean;
	pattern: string;
	matchCase: boolean;
	separators: string | null;
	capture: boolean;
	limit: number;
	from: number;
	to: number;
}

function createBuffer(text: string): ITextBuffer {
	const builder = new PieceTreeTextBufferBuilder();
	builder.acceptChunk(text);
	return builder.finish().create(DefaultEndOfLine.LF).textBuffer;
}

/** The part of a text model that a search needs. */
function createModel(buffer: ITextBuffer): TextModel {
	const model = {
		getLineCount: () => buffer.getLineCount(),
		getEOL: () => buffer.getEOL(),
		getLineMaxColumn: (line: number) => buffer.getLineLength(line) + 1,
		getFullModelRange: () => new Range(1, 1, buffer.getLineCount(), buffer.getLineLength(buffer.getLineCount()) + 1),
		getLineContent: (line: number) => buffer.getLineContent(line),
		getValueInRange: (range: Range, eol: EndOfLinePreference) => buffer.getValueInRange(range, eol),
		getOffsetAt: (position: Position) => buffer.getOffsetAt(position.lineNumber, position.column),
		getPositionAt: (offset: number) => buffer.getPositionAt(offset),
	};
	return model as unknown as TextModel;
}

function toPosition(buffer: ITextBuffer, number: number): Position {
	const lineNumber = 1 + number % buffer.getLineCount();
	return new Position(lineNumber, 1 + Math.floor(number / 1000) % (buffer.getLineLength(lineNumber) + 1));
}

function describe(match: FindMatch | null): unknown {
	return match && [`${match.range}`, match.matches && Array.from(match.matches, text => text ?? null)];
}

export function textModelSearch(input: { text: string; crlf: boolean; searches: Search[] }): unknown {
	const buffer = createBuffer(input.text);
	buffer.setEOL(input.crlf ? '\r\n' : '\n');
	const model = createModel(buffer);
	return input.searches.map(search => {
		const params = new SearchParams(search.pattern, search.isRegex, search.matchCase, search.separators);
		const data = params.parseSearchRequest();
		const from = toPosition(buffer, search.from);
		const to = toPosition(buffer, search.to);
		const find = (range: Range) => TextModelSearch.findMatches(model, params, range, search.capture, search.limit).map(describe);
		return [
			isMultilineRegexSource(search.pattern),
			data?.simpleSearch ?? null,
			data?.regex.multiline ?? null,
			!!data?.wordSeparators,
			find(model.getFullModelRange()),
			find(Range.fromPositions(from, to)),
			describe(TextModelSearch.findNextMatch(model, params, from, search.capture)),
			describe(TextModelSearch.findPreviousMatch(model, params, from, search.capture)),
		];
	});
}
