import { ArrayEdit, ArrayReplacement } from '../../upstream/src/vs/editor/common/core/edits/arrayEdit.js';
import { AnnotationReplacement, Edit } from '../../upstream/src/vs/editor/common/core/edits/edit.js';
import { LengthEdit, LengthReplacement } from '../../upstream/src/vs/editor/common/core/edits/lengthEdit.js';
import { AnnotatedStringEdit, applyEditsToRanges, BaseStringEdit, IEditData, StringEdit, StringReplacement, VoidEditData } from '../../upstream/src/vs/editor/common/core/edits/stringEdit.js';
import { OffsetRange } from '../../upstream/src/vs/editor/common/core/ranges/offsetRange.js';
import { StringText } from '../../upstream/src/vs/editor/common/core/text/abstractText.js';
import '../../upstream/src/vs/editor/common/core/text/positionToOffset.js';
import { attempt } from './attempt.js';

export type RawEdit = [number, number | null, string][];

interface Input {
	text: string;
	e1: RawEdit;
	e2: RawEdit;
	e3: RawEdit;
	ranges: number[];
	eol: '\n' | '\r\n';
	unsorted: [number, number, string][];
}

/** A number from 0 to `max`; small ones are more frequent. */
export function pick(number: number, max: number): number {
	return Math.floor(number % (max + 1) / (1 + number % 3));
}

export function toEdit(raw: RawEdit, length: number): StringEdit {
	const result: StringReplacement[] = [];
	let last = 0;
	for (const [start, end, text] of raw) {
		const from = last + pick(start, length - last);
		const to = end === null ? from : from + pick(end, length - from);
		result.push(new StringReplacement(new OffsetRange(from, to), text));
		last = to;
	}
	return new StringEdit(result);
}

const list = (items: readonly unknown[]) => `[${items.join(', ')}]`;
const codeUnits = (text: string) => Array.from({ length: text.length }, (_, i) => text.charCodeAt(i));

export function stringEdit(input: Input): unknown {
	const { text: s0, eol } = input;
	const e1 = toEdit(input.e1, s0.length);
	const s1 = e1.apply(s0);
	const e2 = toEdit(input.e2, s1.length);
	const other = toEdit(input.e3, s0.length);
	const sorted = [...input.ranges].sort((a, b) => a - b);
	const ranges: OffsetRange[] = [];
	for (let i = 0; i < sorted.length; i += 2) {
		ranges.push(new OffsetRange(sorted[i], sorted[i + 1]));
	}
	const split = e1.decomposeSplit(r => r.newText.length % 2 === 1);
	const swapped = BaseStringEdit.trySwap(e1, e2);
	const offsets: (number | null)[] = [];
	for (let i = 0; i <= s0.length + 1; i++) {
		offsets.push(e1.applyToOffset(i), e1.applyToOffsetOrUndefined(i) ?? null);
	}
	const inverseOffsets: number[] = [];
	for (let i = 0; i <= s1.length + 1; i++) {
		inverseOffsets.push(e1.applyInverseToOffset(i));
	}
	return [
		`${e1}`,
		s1,
		attempt(() => new StringEdit(input.unsorted.map(([start, length, text]) => new StringReplacement(OffsetRange.ofStartAndLength(start, length), text))).toString()),
		`${e1.inverse(s0)}`,
		`${e1.normalize()}`,
		`${e1.compose(e2)}`,
		list(e1.getNewRanges()),
		e1.getJoinedReplaceRange()?.toString() ?? null,
		e1.isEmpty(),
		e1.getLengthDelta(),
		e1.getNewDataLength(s0.length),
		offsets,
		inverseOffsets,
		...ranges.flatMap(range => [
			`${e1.applyToOffsetRange(range)}`,
			e1.applyToOffsetRangeOrUndefined(range)?.toString() ?? null,
		]),
		`${split.e1} ${split.e2}`,
		...(swapped ? [`${swapped.e1} ${swapped.e2}`] : []),
		`${e1.rebaseSkipConflicting(other)}`,
		e1.tryRebase(other)?.toString() ?? null,
		e1.equals(other),
		e1.normalize().equals(other.normalize()),
		e1.equals(StringEdit.fromJson(e1.toJson())),
		e1.toJson(),
		e1.isNeutralOn(s0),
		`${e1.removeCommonSuffixPrefix(s0)}`,
		`${e1.removeCommonSuffixAndPrefix(s0)}`,
		`${e1.normalizeEOL(eol)}`,
		`${e1.normalizeOnSource(s0)}`,
		e1.applyOnText(new StringText(s0)).value,
		`${StringEdit.parse(`${e1}`)}`,
		BaseStringEdit.composeOrUndefined([e1, e2])?.toString() ?? null,
		`${StringEdit.compose([e1, e2])} ${StringEdit.compose([])}`,
		attempt(() => StringEdit.composeSequentialReplacements([...[...e1.replacements].reverse(), ...e2.replacements]).toString()),
		list(applyEditsToRanges(ranges, e1)),
		`${StringEdit.single(StringReplacement.insert(1, eol))} ${StringEdit.insert(1, eol)} ${StringEdit.replace(new OffsetRange(0, 1), eol)} ${StringEdit.delete(new OffsetRange(1, 2))}`,
		...e1.replacements.flatMap(r => [
			r.replace(s0),
			r.isNeutralOn(s0),
			r.getLengthDelta(),
			r.isEmpty,
			`${r.getRangeAfterReplace()}`,
			`${r.toEdit()}`,
			`${r.delta(3)}`,
		]),
		runAnnotated(e1, e2),
		runLengths(e1, e2, s0),
		runArrays(e1, e2, s0),
	];
}

class Data implements IEditData<Data> {
	constructor(readonly value: number) { }
	join(other: Data): Data | undefined {
		return this.value % 2 === other.value % 2 ? new Data(this.value + other.value) : undefined;
	}
}

function runAnnotated(e1: StringEdit, e2: StringEdit): unknown {
	const a1 = e1.mapData(r => new Data(r.getNewLength()));
	const a2 = e2.mapData(r => new Data(r.getNewLength()));
	const describe = (edit: AnnotatedStringEdit<Data>) => `${edit} ${list(edit.replacements.map(r => r.data.value))}`;
	const first = a1.replacements.at(0);
	return [
		describe(a1.normalize()),
		describe(a1.compose(a2)),
		describe(AnnotatedStringEdit.compose([a1, a2])),
		describe(AnnotatedStringEdit.compose<Data>([])),
		`${a1.toStringEdit()} ${a1.toStringEdit(r => r.data.value % 2 === 0)}`,
		a1.equals(a1.normalize()),
		...(first ? [
			describe(AnnotatedStringEdit.single(first)),
			describe(AnnotatedStringEdit.replace(new OffsetRange(0, 1), 'x', first.data)),
			describe(AnnotatedStringEdit.insert(1, 'x', first.data)),
			describe(AnnotatedStringEdit.delete(new OffsetRange(0, 1), first.data)),
		] : []),
		`${e1.mapData(() => new VoidEditData()).normalize()}`,
	];
}

function runLengths(e1: StringEdit, e2: StringEdit, s0: string): unknown {
	const l1 = LengthEdit.fromEdit(e1);
	const l2 = LengthEdit.fromEdit(e2);
	const annotated = (edit: StringEdit) => new Edit(edit.replacements.map(r => new AnnotationReplacement(r.replaceRange, r.getNewLength(), r.getNewLength() % 2)));
	const describe = (edit: Edit<AnnotationReplacement<number>>) => `${edit} ${list(edit.replacements.map(r => r.annotation))}`;
	return [
		`${l1}`,
		`${l1.compose(l2)}`,
		`${LengthEdit.compose([l1, l2])} ${LengthEdit.compose([])}`,
		`${l1.inverse()}`,
		l1.applyArray(codeUnits(s0), -1),
		l1.equals(l1.inverse().inverse()),
		l1.equals(l2),
		`${LengthEdit.single(LengthReplacement.create(1, 3, 5))} ${LengthEdit.insert(1, 2)} ${LengthEdit.replace(new OffsetRange(0, 1), 3)} ${LengthEdit.delete(new OffsetRange(1, 2))}`,
		describe(annotated(e1).normalize()),
		describe(annotated(e1).compose(annotated(e2))),
		annotated(e1).equals(annotated(e2)),
		describe(Edit.single(new AnnotationReplacement(new OffsetRange(0, 1), 2, 3))),
	];
}

function runArrays(e1: StringEdit, e2: StringEdit, s0: string): unknown {
	const toArrayEdit = (edit: StringEdit) => new ArrayEdit(edit.replacements.map(r => new ArrayReplacement(r.replaceRange, codeUnits(r.newText))));
	const describe = (edit: ArrayEdit<number>) => edit.replacements.map(r => [`${r.replaceRange}`, r.newValue]);
	const a1 = toArrayEdit(e1);
	const a2 = toArrayEdit(e2);
	return [
		a1.apply(codeUnits(s0)),
		describe(a1.compose(a2)),
		describe(a1.inverse(codeUnits(s0))),
		a1.equals(a2),
		a1.equals(toArrayEdit(e1)),
		describe(ArrayEdit.single(new ArrayReplacement(new OffsetRange(0, 1), [1]))),
		describe(ArrayEdit.insert(1, [2])),
		describe(ArrayEdit.replace(new OffsetRange(0, 1), [3])),
		describe(ArrayEdit.delete(new OffsetRange(1, 2))),
	];
}
