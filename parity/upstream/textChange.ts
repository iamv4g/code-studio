import { decodeUTF16LE } from '../../upstream/src/vs/editor/common/core/stringBuilder.js';
import { compressConsecutiveTextChanges, TextChange } from '../../upstream/src/vs/editor/common/core/textChange.js';
import { RawEdit, toEdit } from './stringEdit.js';

interface Input {
	text: string;
	e1: RawEdit;
	e2: RawEdit;
	units: number[];
	position: number;
	offset: number;
	more: RawEdit[];
}

function toChanges(raw: RawEdit, text: string): [TextChange[], string] {
	const edit = toEdit(raw, text.length);
	let delta = 0;
	const changes = edit.replacements.map(e => {
		const start = e.replaceRange.start;
		const change = new TextChange(start, e.replaceRange.substring(text), start + delta, e.newText);
		delta += e.getLengthDelta();
		return change;
	});
	return [changes, edit.apply(text)];
}

const codeUnits = (text: string) => Array.from({ length: text.length }, (_, i) => text.charCodeAt(i));

const describe = (change: TextChange) => [
	`${change}`,
	change.oldPosition,
	change.oldText,
	change.oldLength,
	change.oldEnd,
	change.newPosition,
	change.newText,
	change.newLength,
	change.newEnd,
	change.writeSize(),
];

export function textChange({ text, e1, e2, units, position, offset, more }: Input): unknown {
	const [c1, after] = toChanges(e1, text);
	const [c2, afterSecond] = toChanges(e2, after);
	let chain = compressConsecutiveTextChanges(c1, c2);
	let current = afterSecond;
	for (const raw of more) {
		const [changes, next] = toChanges(raw, current);
		chain = compressConsecutiveTextChanges(chain, changes);
		current = next;
	}
	const change = new TextChange(position, String.fromCharCode(...units), offset, text);
	const buffer = new Uint8Array(offset + change.writeSize());
	const end = change.write(buffer, offset);
	const read: TextChange[] = [];
	const readEnd = TextChange.read(buffer, offset, read);
	return [
		compressConsecutiveTextChanges(c1, c2).map(describe),
		compressConsecutiveTextChanges(c2, c1).map(describe),
		chain.map(describe),
		compressConsecutiveTextChanges(null, c2) === c2,
		compressConsecutiveTextChanges(c1, c2) === c2,
		end,
		[...buffer],
		readEnd,
		read[0].oldPosition,
		codeUnits(read[0].oldText),
		read[0].newPosition,
		read[0].newText,
		codeUnits(decodeUTF16LE(buffer, offset + 12, units.length)),
	];
}
