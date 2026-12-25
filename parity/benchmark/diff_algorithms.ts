import { IDiffChange, LcsDiff, stringDiff } from '../../upstream/src/vs/base/common/diff/diff.js';
import { LineRange } from '../../upstream/src/vs/editor/common/core/ranges/lineRange.js';
import { DiffAlgorithmResult } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/algorithms/diffAlgorithm.js';
import { DynamicProgrammingDiffing } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/algorithms/dynamicProgrammingDiffing.js';
import { MyersDiffAlgorithm } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/algorithms/myersDiffAlgorithm.js';
import { LineSequence } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/lineSequence.js';
import { LineRangeFragment } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/utils.js';
import { DetailedLineRangeMapping } from '../../upstream/src/vs/editor/common/diff/rangeMapping.js';
import { check, keep, measure } from './measure.js';

let seed = 1;
const below = (max: number) => (seed = seed * 48271 % 2147483647) % max;
const numbers = (length: number, max: number) => Array.from({ length }, () => below(max));
const change = (list: number[], perThousand: number) => list.flatMap(number => {
	switch (below(1000) < perThousand ? below(3) : 3) {
		case 0: return [];
		case 1: return [number, below(100000)];
		case 2: return [below(100000)];
		default: return [number];
	}
});
const describe = ({ diffs }: DiffAlgorithmResult) => `${diffs.length} ${diffs[0]} ${diffs[diffs.length - 1]}`;

const myers = new MyersDiffAlgorithm();
const dynamic = new DynamicProgrammingDiffing();
const measureMyers = (name: string, list: number[], perThousand: number) => measureOther(name, list, change(list, perThousand));
function measureOther(name: string, first: number[], second: number[]): void {
	const a = new LineSequence(first, []), b = new LineSequence(second, []);
	check(`myers: ${name}`, describe(myers.compute(a, b)));
	measure(`myers: ${name}`, 1, () => keep(myers.compute(a, b).diffs.length));
}
function measureDynamic(name: string, list: number[], perThousand: number): void {
	const a = new LineSequence(list, []), b = new LineSequence(change(list, perThousand), []);
	const compute = () => dynamic.compute(a, b, undefined, offset1 => offset1 % 2 === 0 ? 0.99 : 1.5);
	check(`dynamic: ${name}`, describe(compute()));
	measure(`dynamic: ${name}`, 1, () => keep(compute().diffs.length));
}

measureMyers('100 of 100000 changed', numbers(100000, 50000), 1);
measureMyers('100 of 5000 changed', numbers(5000, 2500), 20);
measureMyers('1000 of 5000 changed', numbers(5000, 2500), 200);
measureMyers('3000 characters, 600 changed', numbers(3000, 40), 200);
measureMyers('100 characters, 10 changed', numbers(100, 40), 100);
measureOther('4000 characters, all different', numbers(4000, 40), numbers(4001, 41));
measureDynamic('800 lines, 40 changed', numbers(800, 400), 50);
measureDynamic('200 characters, 20 changed', numbers(200, 40), 100);
measureDynamic('20 characters, 2 changed', numbers(20, 40), 100);

const lines = numbers(400, 40).map(number => `  final value${number} = compute(${number}); // Tính tổng số lượng dòng`);
const source = new DetailedLineRangeMapping(new LineRange(1, 2), new LineRange(1, 2), undefined);
const fragments = Array.from({ length: 100 }, (_, i) => new LineRangeFragment(new LineRange(4 * i + 1, 4 * i + 5), lines, source));
measure('fragments: compare 100 with 100', 10000, () => {
	let similar = 0;
	for (const a of fragments) {
		for (const b of fragments) {
			if (a.computeSimilarity(b) > 0.9) { similar++; }
		}
	}
	keep(similar);
});

const describeChanges = (changes: IDiffChange[]) => {
	const { originalStart, originalLength, modifiedStart, modifiedLength } = changes[changes.length - 1];
	return `${changes.length} [${originalStart}, ${originalStart + originalLength}) -> [${modifiedStart}, ${modifiedStart + modifiedLength})`;
};
function measureLcs(name: string, list: number[], perThousand: number): void {
	const a = new Int32Array(list), b = new Int32Array(change(list, perThousand));
	const compute = () => new LcsDiff({ getElements: () => a }, { getElements: () => b }).ComputeDiff(true).changes;
	check(`lcs: ${name}`, describeChanges(compute()));
	measure(`lcs: ${name}`, 1, () => keep(compute().length));
}
measureLcs('100 of 100000 changed', numbers(100000, 50000), 1);
measureLcs('1000 of 5000 changed', numbers(5000, 2500), 200);
measureLcs('3000 characters, 600 changed', numbers(3000, 40), 200);
measureLcs('100 characters, 10 changed', numbers(100, 40), 100);
measureLcs('4000 characters, 4000 changed', numbers(4000, 40), 1000);
const text = lines.slice(0, 20).join('\n');
const changed = text.replaceAll('số', 'các số').replaceAll('compute', 'sum');
const computeText = () => stringDiff(text, changed, true);
check('lcs: 20 lines of text', describeChanges(computeText()));
measure('lcs: 20 lines of text', 100, () => keep(computeText().length));
