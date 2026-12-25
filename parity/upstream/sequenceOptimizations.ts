import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { OffsetPair, SequenceDiff } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/algorithms/diffAlgorithm.js';
import { MyersDiffAlgorithm } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/algorithms/myersDiffAlgorithm.js';
import { extendDiffsToEntireWordIfAppropriate, optimizeSequenceDiffs, removeShortMatches, removeVeryShortMatchingLinesBetweenDiffs, removeVeryShortMatchingTextBetweenLongDiffs } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/heuristicSequenceOptimizations.js';
import { LineSequence } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/lineSequence.js';
import { LinesSliceCharSequence } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/linesSliceCharSequence.js';
import { withLargeArrays } from './diffAlgorithms.js';

// Two diffs with a short text between them can both be extended over it. Upstream joins them only
// when they touch each other and not when they overlap, see port/notes/diff.md. It asks nowhere
// else whether two pairs are equal. All scenarios compare with this rule.
OffsetPair.prototype.equals = function (end) {
	return this.offset1 <= end.offset1;
};

export function sequenceOptimizations({ first, second }: { first: string; second: string }): unknown {
	const lines1 = first.split('\n');
	const lines2 = second.split('\n');

	const hashes = new Map<string, number>();
	const lineSequence = (lines: string[]) => new LineSequence(lines.map(line => {
		const text = line.replace(/ /g, '');
		if (!hashes.has(text)) {
			hashes.set(text, hashes.size);
		}
		return hashes.get(text)!;
	}), lines);
	const characters = (lines: string[]) => new LinesSliceCharSequence(lines, new Range(1, 1, lines.length, lines[lines.length - 1].length + 1), true);

	const indentation = ' '.repeat(499 + lines1.length % 3);
	const farInside = (lines: string[]) => lineSequence(lines.map(line => indentation + line));

	const sequence1 = lineSequence(lines1);
	const sequence2 = lineSequence(lines2);
	const slice1 = characters(lines1);
	const slice2 = characters(lines2);
	const { ofLines, diffs } = withLargeArrays(() => ({
		ofLines: new MyersDiffAlgorithm().compute(sequence1, sequence2).diffs,
		diffs: new MyersDiffAlgorithm().compute(slice1, slice2).diffs,
	}));

	// Upstream changes the lists that it is given.
	const optimizedLines = optimizeSequenceDiffs(sequence1, sequence2, [...ofLines]);
	const optimized = optimizeSequenceDiffs(slice1, slice2, [...diffs]);
	const words = extendDiffsToEntireWordIfAppropriate(slice1, slice2, [...optimized], (sequence, offset) => sequence.findWordContaining(offset));
	const subWords = extendDiffsToEntireWordIfAppropriate(slice1, slice2, [...words], (sequence, offset) => sequence.findSubWordContaining(offset), true);
	const removeShortText = (diffs: SequenceDiff[]) => removeVeryShortMatchingTextBetweenLongDiffs(slice1, slice2, [...diffs]);
	const removeShort = (diffs: SequenceDiff[]) => removeShortMatches(slice1, slice2, [...diffs]);
	return [
		ofLines,
		optimizedLines,
		optimizeSequenceDiffs(farInside(lines1), farInside(lines2), [...ofLines]),
		removeVeryShortMatchingLinesBetweenDiffs(sequence1, sequence2, [...ofLines]),
		removeVeryShortMatchingLinesBetweenDiffs(sequence1, sequence2, [...optimizedLines]),
		diffs,
		optimized,
		words,
		subWords,
		removeShort(diffs),
		removeShortText(diffs),
		removeShortText(removeShort(words)),
		removeShortText(removeShort(subWords)),
	].map(result => result.join(' '));
}
