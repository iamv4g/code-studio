import { DefaultLinesDiffComputer } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/defaultLinesDiffComputer.js';
import { LinesDiff } from '../../upstream/src/vs/editor/common/diff/linesDiffComputer.js';
import { DetailedLineRangeMapping } from '../../upstream/src/vs/editor/common/diff/rangeMapping.js';
import { withLargeArrays } from './diffAlgorithms.js';

interface Input {
	original: string[];
	modified: string[];
	ignoreTrimWhitespace: boolean;
	computeMoves: boolean;
	extendToSubwords: boolean;
}

export function defaultLinesDiff({ original, modified, ...others }: Input): unknown {
	const options = { ...others, maxComputationTimeMs: 0 };
	const computer = new DefaultLinesDiffComputer();
	return withLargeArrays(() => {
		const { diff, rawChanges } = computer.computeDiffWithRawChanges(original, modified, options);
		return [
			result(diff),
			rawChanges.join(' '),
			result(computer.computeDiff(original, modified, options)),
		];
	});
}

const result = (diff: LinesDiff) => [
	diff.hitTimeout,
	changes(diff.changes),
	...diff.moves.map(move => [`${move.lineRangeMapping}`, changes(move.changes)]),
];

const changes = (changes: readonly DetailedLineRangeMapping[]) => changes.map(change => [`${change}`, change.innerChanges!.join(' ')]);
