import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { TextEdit, TextReplacement } from '../../upstream/src/vs/editor/common/core/edits/textEdit.js';
import { ISingleEditOperation } from '../../upstream/src/vs/editor/common/core/editOperation.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { LineRange } from '../../upstream/src/vs/editor/common/core/ranges/lineRange.js';
import { OffsetRange } from '../../upstream/src/vs/editor/common/core/ranges/offsetRange.js';
import { AbstractText, ArrayText, StringText } from '../../upstream/src/vs/editor/common/core/text/abstractText.js';
import '../../upstream/src/vs/editor/common/core/text/positionToOffset.js';
import { attempt } from './attempt.js';
import { pick } from './stringEdit.js';

type RawEdit = [number, number | null, string][];

interface Input {
	text: string;
	e1: RawEdit;
	e2: RawEdit;
	position: number[];
	range: number[];
	offsets: number[];
	free: [number[], string][];
}

function toEdit(raw: RawEdit, text: StringText): TextEdit {
	const length = text.value.length;
	const result: TextReplacement[] = [];
	let last = 0;
	for (const [start, end, newText] of raw) {
		const from = last + pick(start, length - last);
		const to = end === null ? from : from + pick(end, length - from);
		result.push(new TextReplacement(text.getTransformer().getRange(new OffsetRange(from, to)), newText));
		last = to;
	}
	return new TextEdit(result);
}

function operation({ range, text, forceMoveMarkers }: ISingleEditOperation): unknown {
	return [`${range}`, text, forceMoveMarkers ?? null];
}

const list = (items: readonly unknown[]) => `[${items.join(', ')}]`;

export function textEdit(input: Input): unknown {
	const s0 = new StringText(input.text);
	const e1 = toEdit(input.e1, s0);
	const s1 = new StringText(e1.apply(s0));
	const e2 = toEdit(input.e2, s1);
	const position = new Position(input.position[0], input.position[1]);
	const [r0, r1, r2, r3] = input.range;
	const range = new Range(r0, r1, r2, r3);
	const [o0, o1] = input.offsets.map(x => x % (s0.value.length + 1));
	const offsets = o0 < o1 ? new OffsetRange(o0, o1) : new OffsetRange(o1, o0);
	const free = input.free.map(([[a, b, c, d], text]) => new TextReplacement(new Range(a, b, c, d), text));
	const t = s0.getTransformer();
	return [
		e1.toString(undefined),
		s1.value,
		e1.normalize().toString(undefined),
		e1.compose(e2).toString(undefined),
		e1.inverse(s0).toString(undefined),
		list(e1.getNewRanges()),
		attempt(() => `${e1.mapPosition(position)}`),
		attempt(() => `${e1.mapRange(range)}`),
		attempt(() => `${e1.inverseMapPosition(position, s0)}`),
		attempt(() => `${e1.inverseMapRange(range, s0)}`),
		attempt(() => `${e1.toReplacement(s0)}`),
		attempt(() => `${TextReplacement.joinReplacements([...e1.replacements], s0)}`),
		e1.equals(e2),
		e1.equals(new TextEdit([...e1.replacements])),
		e1.toString(s0),
		TextEdit.fromStringEdit(t.getStringEdit(e1), s0).toString(undefined),
		`${t.getStringEdit(e1)}`,
		t.getTextEdit(t.getStringEdit(e1)).toString(undefined),
		`${TextEdit.insert(position, 'x').toString(undefined)} ${TextEdit.delete(range).toString(undefined)} ${TextEdit.replace(range, 'y').toString(undefined)}`,
		...e1.replacements.flatMap(r => [
			r.isEmpty,
			operation(r.toSingleEditOperation()),
			r.toEdit().toString(undefined),
			`${r.extendToCoverRange(range, s0)}`,
			`${r.extendToFullLine(s0)}`,
			`${r.removeCommonPrefix(s0)}`,
			`${r.removeCommonSuffix(s0)}`,
			`${r.removeCommonPrefixAndSuffix(s0)}`,
			r.isEffectiveDeletion(s0),
		]),
		`${TextReplacement.delete(range)}`,
		runFree(free, s0),
		runText(s0, range, offsets),
		runText(new ArrayText(s0.getLines()), range, undefined),
		[
			Array.from({ length: s0.value.length + 2 }, (_, i) => `${t.getPosition(i)}`),
			t.getOffset(position),
			`${t.getOffsetRange(range)}`,
			`${t.getRange(offsets)}`,
			`${t.getTextLength(offsets)}`,
			`${t.textLength}`,
			Array.from({ length: t.textLength.lineCount + 1 }, (_, i) => t.getLineLength(i + 1)),
			t.text,
		],
	];
}

function runFree(free: TextReplacement[], text: StringText): unknown {
	let errors = 0;
	const handler = errorHandler.getUnexpectedErrorHandler();
	errorHandler.setUnexpectedErrorHandler(() => errors++);
	try {
		return [
			attempt(() => TextEdit.fromParallelReplacementsUnsorted(free).toString(undefined)),
			attempt(() => new TextEdit(free).apply(text)),
			errors,
		];
	} finally {
		errorHandler.setUnexpectedErrorHandler(handler);
	}
}

function runText(text: AbstractText, range: Range, offsets: OffsetRange | undefined): unknown {
	const lineCount = text.length.lineCount + 1;
	const clamp = (line: number) => Math.min(Math.max(line, 1), lineCount);
	const inside = new Range(clamp(range.startLineNumber), range.startColumn, clamp(range.endLineNumber), range.endColumn);
	return [
		text.getValue(),
		text.getValueOfRange(inside),
		`${text.length}`,
		`${text.endPositionExclusive}`,
		`${text.lineRange}`,
		...(offsets ? [text.getValueOfOffsetRange(offsets)] : []),
		Array.from({ length: lineCount }, (_, i) => [text.getLineLength(i + 1), text.getLineAt(i + 1)]).flat(),
		text.getLines(),
		text.getLinesOfRange(new LineRange(inside.startLineNumber, inside.endLineNumber + 1)),
		text.equals(new StringText(text.getValue())),
		text.equals(new StringText(`${text.getValue()}x`)),
	];
}
