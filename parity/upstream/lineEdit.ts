import { LineEdit, LineReplacement, SerializedLineEdit } from '../../upstream/src/vs/editor/common/core/edits/lineEdit.js';
import { LineRange } from '../../upstream/src/vs/editor/common/core/ranges/lineRange.js';
import { StringText } from '../../upstream/src/vs/editor/common/core/text/abstractText.js';
import '../../upstream/src/vs/editor/common/core/text/positionToOffset.js';
import { attempt } from './attempt.js';
import { RawEdit, toEdit } from './stringEdit.js';

type RawLineEdit = [number, number, string[]][];

interface Input {
	lines: string[];
	e1: RawLineEdit;
	e2: RawLineEdit;
	textEdit: RawEdit;
	range: [number, number];
	unsorted: [number, number, number][];
}

function toLineEdit(raw: RawLineEdit, lineCount: number): LineEdit {
	const result: LineReplacement[] = [];
	let last = 1;
	for (const [skip, length, lines] of raw) {
		const start = Math.min(last + skip, lineCount + 1);
		const end = Math.min(start + length, lineCount + 1);
		result.push(new LineReplacement(new LineRange(start, end), lines));
		last = end;
	}
	return new LineEdit(result);
}

export function lineEdit(input: Input): unknown {
	const { lines } = input;
	const text = new StringText(lines.join('\n'));
	const e1 = toLineEdit(input.e1, lines.length);
	const e2 = toLineEdit(input.e2, lines.length);
	const range = LineRange.ofLength(...input.range);
	const fromStringEdit = () => LineEdit.fromStringEdit(toEdit(input.textEdit, text.value.length), text);
	return [
		`${e1}`,
		e1.isEmpty(),
		e1.apply(lines),
		`${e1.inverse(lines)}`,
		attempt(() => `${e1.toEdit(text)}`),
		e1.serialize(),
		`${LineEdit.deserialize(e1.serialize() as SerializedLineEdit)}`,
		`[${e1.getNewLineRanges().join(', ')}]`,
		Array.from({ length: lines.length + 1 }, (_, i) => e1.mapLineNumber(i + 1)),
		attempt(() => `${e1.mapLineRange(range)}`),
		attempt(() => `${e1.mapBackLineRange(range, lines)}`),
		e1.touches(e2),
		attempt(() => `${e2.rebase(e1)}`),
		e1.humanReadablePatch(lines),
		e1.humanReadablePatch(lines.slice(Math.floor(lines.length / 2))),
		attempt(() => `${fromStringEdit()}`),
		attempt(() => fromStringEdit().toEdit(text).apply(text.value)),
		attempt(() => LineEdit.createFromUnsorted(input.unsorted.map(([start, length, id]) => new LineReplacement(LineRange.ofLength(start, length), [`${id}`]))).toString()),
		...e1.replacements.flatMap(r => [
			`${r.toSingleTextEdit(text)}`,
			`${r.toSingleEdit(text)}`,
			`${r.toLineEdit()}`,
			`${r.removeCommonSuffixPrefixLines(text)}`,
			r === r.removeCommonSuffixPrefixLines(text),
		]),
	];
}
