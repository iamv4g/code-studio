import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { ColumnRange } from '../../upstream/src/vs/editor/common/core/ranges/columnRange.js';
import { OffsetRange } from '../../upstream/src/vs/editor/common/core/ranges/offsetRange.js';
import { RangeSingleLine } from '../../upstream/src/vs/editor/common/core/ranges/rangeSingleLine.js';
import { attempt } from './attempt.js';

export function columnRange([a0, a1, b0, b1, line, lines, start, length]: number[]): unknown {
	const other = new ColumnRange(b0, b0 + length);
	const range = new Range(line, b0, line + lines, b1);
	const single = RangeSingleLine.fromRange(range);
	return [
		attempt(() => {
			const columns = new ColumnRange(a0, a1);
			return [
				columns,
				columns.equals(other),
				columns.equals(new ColumnRange(a0, a1)),
				columns.toRange(line),
				columns.toZeroBasedOffsetRange(),
				new RangeSingleLine(line, columns).toRange(),
			];
		}),
		ColumnRange.fromOffsetRange(new OffsetRange(start, start + length)),
		single ? [single.lineNumber, single.columnRange, single.toRange()] : null,
	];
}
