import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { DefaultEndOfLine, EndOfLinePreference, ValidAnnotatedEditOperation } from '../../upstream/src/vs/editor/common/model.js';
import { PieceTreeTextBuffer } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.js';
import { PieceTreeTextBufferBuilder } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBufferBuilder.js';

interface Edit {
	place: [number, number, number, number];
	empty: boolean;
	order: number;
	text: string | null;
	move: boolean;
	auto: boolean;
	tracked: boolean;
}

interface Round {
	eol: number | null;
	undo: boolean;
	trim: boolean;
	repeat: number;
	overlap: boolean;
	inside: boolean;
	edits: Edit[];
}

function toEdits(buffer: PieceTreeTextBuffer, round: Round): ValidAnnotatedEditOperation[] {
	const inputs: Edit[] = [];
	for (let i = 0; i < round.repeat; i++) {
		inputs.push(...round.edits);
	}
	const inside = round.inside && buffer.getEOL() === '\r\n';
	const positions: Position[] = [];
	for (const { place: [a, b, c, d] } of inputs) {
		for (const [line, column] of [[a, b], [c, d]]) {
			const lineNumber = 1 + line % buffer.getLineCount();
			const columns = buffer.getLineMaxColumn(lineNumber) + (inside && lineNumber < buffer.getLineCount() ? 1 : 0);
			positions.push(new Position(lineNumber, 1 + column % Math.max(columns, 1)));
		}
	}
	if (!round.overlap) {
		positions.sort(Position.compare);
	}
	const edits = inputs.map((input, i) => ({
		order: input.order,
		edit: new ValidAnnotatedEditOperation(
			i % 2 === 0 ? { major: i, minor: 1 } : null,
			Range.fromPositions(positions[2 * i], input.empty ? undefined : positions[2 * i + 1]),
			input.text,
			input.move,
			input.auto,
			input.tracked,
		),
	}));
	return [0, 1, 2, 3, 4, 5, 6].flatMap(part => edits.filter(({ order }) => order % 7 === part).map(({ edit }) => edit));
}

function describe(buffer: PieceTreeTextBuffer): unknown[] {
	const lines: string[] = [];
	for (let line = 1; line <= buffer.getLineCount() && line < 20; line++) {
		lines.push([
			buffer.getLineMinColumn(line),
			buffer.getLineMaxColumn(line),
			buffer.getLineFirstNonWhitespaceColumn(line),
			buffer.getLineLastNonWhitespaceColumn(line),
		].join(' '));
	}
	const length = buffer.getLength();
	return [
		buffer.getBOM(),
		buffer.getEOL(),
		length,
		buffer.getLineCount(),
		buffer.mightContainRTL(),
		buffer.mightContainUnusualLineTerminators(),
		buffer.mightContainNonBasicASCII(),
		buffer.createSnapshot(true).read(),
		buffer.getLinesContent().join('|'),
		lines,
		`${buffer.getRangeAt(Math.floor(length / 3), Math.floor(length / 2))}`,
	];
}

function applied(body: () => unknown): unknown {
	try {
		return body();
	} catch (error) {
		return (error as Error).message;
	}
}

function run(buffer: PieceTreeTextBuffer, original: PieceTreeTextBuffer, round: Round): unknown[] {
	if (round.eol !== null) {
		buffer.setEOL(round.eol === 0 ? '\n' : '\r\n');
	}
	const edits = toEdits(buffer, round);
	const results: unknown[] = [
		applied(() => {
			const result = buffer.applyEdits(edits, round.trim, round.undo);
			return [
				result.reverseEdits && result.reverseEdits.map(edit => [edit.identifier?.major ?? null, edit.identifier?.minor ?? null, `${edit.range}`, edit.text, edit.textChange.oldPosition, edit.textChange.oldText, edit.textChange.newPosition, edit.textChange.newText]),
				result.changes.map(change => [`${change.range}`, change.rangeOffset, change.rangeLength, change.text, change.forceMoveMarkers]),
				result.trimAutoWhitespaceLineNumbers,
			];
		}),
		describe(buffer),
		buffer.equals(original),
	];
	for (const { range } of edits.slice(0, 5)) {
		if (range.endLineNumber <= buffer.getLineCount() && range.startColumn <= buffer.getLineMaxColumn(range.startLineNumber) && range.endColumn <= buffer.getLineMaxColumn(range.endLineNumber)) {
			for (const eol of [EndOfLinePreference.TextDefined, EndOfLinePreference.LF, EndOfLinePreference.CRLF]) {
				results.push([buffer.getValueInRange(range, eol), buffer.getValueLengthInRange(range, eol), buffer.getCharacterCountInRange(range, eol)]);
			}
		}
	}
	return results;
}

export function textBuffer(input: { bom: boolean; text: string; rounds: Round[] }): unknown {
	const create = () => {
		const builder = new PieceTreeTextBufferBuilder();
		builder.acceptChunk((input.bom ? '\ufeff' : '') + input.text);
		return builder.finish().create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer;
	};
	const original = create();
	const buffer = create();
	return [describe(buffer), ...input.rounds.flatMap(round => run(buffer, original, round))];
}
