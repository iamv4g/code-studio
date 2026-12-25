import { OffsetRange } from '../../upstream/src/vs/editor/common/core/ranges/offsetRange.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { LinesSliceCharSequence } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/linesSliceCharSequence.js';

interface Input {
	lines: string[];
	range: [number, number, number, number];
	considerWhitespaceChanges: boolean;
	step: number;
}

export function linesSliceCharSequence({ lines, range, considerWhitespaceChanges, step }: Input): unknown {
	const sequence = new LinesSliceCharSequence(lines, new Range(...range), considerWhitespaceChanges);
	const length = sequence.length;
	const rest = (i: number) => Array.from({ length: Math.floor((length - i) / step) + 1 }, (_, k) => new OffsetRange(i, i + k * step));
	return [
		Array.from({ length }, (_, i) => sequence.getElement(i)),
		sequence.text,
		Array.from({ length: length + 2 }, (_, i) => {
			const offset = i * step % (length + 2) - 1;
			return [offset, sequence.findWordContaining(offset)?.toString() ?? null, sequence.findSubWordContaining(offset)?.toString() ?? null];
		}),
		...Array.from({ length: length + 1 }, (_, i) => [
			sequence.getBoundaryScore(i),
			`${sequence.translateOffset(i)}`,
			`${sequence.translateOffset(i, 'left')}`,
			...(i < length ? [sequence.isStronglyEqual(i, length - 1 - i)] : []),
			...rest(i).map(part => [
				`${sequence.translateRange(part)}`,
				sequence.countLinesIn(part),
				`${sequence.extendToFullLines(part)}`,
				sequence.getText(part),
			]),
		]),
	];
}
