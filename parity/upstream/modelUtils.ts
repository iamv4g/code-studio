import { DefaultEndOfLine } from '../../upstream/src/vs/editor/common/model.js';
import { FixedArray } from '../../upstream/src/vs/editor/common/model/fixedArray.js';
import { guessIndentation } from '../../upstream/src/vs/editor/common/model/indentationGuesser.js';
import { PieceTreeTextBufferBuilder } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBufferBuilder.js';
import { ConstantTimePrefixSumComputer, PrefixSumComputer } from '../../upstream/src/vs/editor/common/model/prefixSumComputer.js';
import { computeIndentLevel } from '../../upstream/src/vs/editor/common/model/utils.js';

function sums(lazy: PrefixSumComputer, constant: ConstantTimePrefixSumComputer): unknown[] {
	const results: unknown[] = [lazy.getCount(), lazy.getTotalSum(), constant.getTotalSum()];
	for (let i = 0; i <= lazy.getCount(); i++) {
		if (lazy.getCount() > 0) {
			results.push(lazy.getPrefixSum(i));
		}
		results.push(constant.getPrefixSum(i));
	}
	for (let sum = -1; sum < lazy.getTotalSum() + 2; sum++) {
		for (const { index, remainder } of [lazy.getIndexOf(sum), constant.getIndexOf(sum)]) {
			results.push(`${index} ${remainder}`);
		}
	}
	return results;
}

export function modelUtils(input: { values: number[]; operations: [number, number, number, number[]][]; lines: string[]; tabSize: number; insertSpaces: boolean }): unknown {
	const lazy = new PrefixSumComputer(new Uint32Array(input.values));
	const constant = new ConstantTimePrefixSumComputer([...input.values]);
	const array = new FixedArray(7);
	const results: unknown[] = [sums(lazy, constant)];
	for (const [kind, place, number, newValues] of input.operations) {
		const index = place % (lazy.getCount() + 1);
		if (kind === 0) {
			results.push(lazy.insertValues(index, new Uint32Array(newValues)));
			constant.insertValues(index, newValues);
			array.insert(place % 8, number);
		} else if (kind === 1) {
			results.push(lazy.removeValues(index, number));
			constant.removeValues(index, number);
			array.delete(place % 8, number);
		} else if (index < lazy.getCount()) {
			results.push(lazy.setValue(index, number));
			constant.setValue(index, number);
			array.set(place % 8, number);
		} else {
			array.replace(place % 8, number, newValues.length);
		}
		results.push(lazy.getCount() === 0 ? null : lazy.getPrefixSum(place % lazy.getCount()));
		results.push(Array.from({ length: 16 }, (_, i) => array.get(i)));
		if (place % 2 === 0) {
			results.push(sums(lazy, constant));
		}
	}

	const builder = new PieceTreeTextBufferBuilder();
	builder.acceptChunk(input.lines.join('\n'));
	const { textBuffer } = builder.finish().create(DefaultEndOfLine.LF);
	const guess = guessIndentation(textBuffer, input.tabSize, input.insertSpaces);
	results.push(sums(lazy, constant), [guess.tabSize, guess.insertSpaces], input.lines.map(line => computeIndentLevel(line, input.tabSize)));
	return results;
}
