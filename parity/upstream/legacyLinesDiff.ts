import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { LineRange } from '../../upstream/src/vs/editor/common/core/ranges/lineRange.js';
import { DiffComputer, LegacyLinesDiffComputer } from '../../upstream/src/vs/editor/common/diff/legacyLinesDiffComputer.js';
import { DetailedLineRangeMapping, RangeMapping } from '../../upstream/src/vs/editor/common/diff/rangeMapping.js';
import { countErrors } from './defaultLinesDiff.js';
// Gives LcsDiff the rule of the port for a search that ends in its first round.
import './lcsDiff.js';

interface Input {
	original: string[];
	modified: string[];
	ignoreTrimWhitespace: boolean;
	computeCharChanges: boolean;
	postProcessCharChanges: boolean;
	limit: number | null;
	step: number;
}

export function legacyLinesDiff({ original, modified, ignoreTrimWhitespace, computeCharChanges, postProcessCharChanges, limit, step }: Input): unknown {
	const maxComputationTime = (limit ?? 0) * step;
	return countErrors(() => {
		const diff = withClock(step, () => new LegacyLinesDiffComputer().computeDiff(original, modified, {
			ignoreTrimWhitespace, maxComputationTimeMs: maxComputationTime, computeMoves: true,
		}));
		const { changes, quitEarly } = withClock(step, () => new DiffComputer(original, modified, {
			shouldComputeCharChanges: computeCharChanges,
			shouldPostProcessCharChanges: postProcessCharChanges,
			shouldIgnoreTrimWhitespace: ignoreTrimWhitespace,
			shouldMakePrettyDiff: true,
			maxComputationTime,
		}).computeDiff());
		return [
			diff.hitTimeout,
			format(diff.changes),
			diff.moves.length,
			quitEarly,
			format(changes.map(change => new DetailedLineRangeMapping(
				lineRange(change.originalStartLineNumber, change.originalEndLineNumber),
				lineRange(change.modifiedStartLineNumber, change.modifiedEndLineNumber),
				change.charChanges?.map(c => new RangeMapping(
					new Range(c.originalStartLineNumber, c.originalStartColumn, c.originalEndLineNumber, c.originalEndColumn),
					new Range(c.modifiedStartLineNumber, c.modifiedStartColumn, c.modifiedEndLineNumber, c.modifiedEndColumn),
				)),
			))),
		];
	});
}

/** With a clock that moves on by `step` milliseconds each time it is asked. */
function withClock<T>(step: number, body: () => T): T {
	const now = Date.now;
	let time = 0;
	Date.now = () => time += step;
	try {
		return body();
	} finally {
		Date.now = now;
	}
}

/** An empty part has the end 0, and starts at the line before it. */
const lineRange = (start: number, end: number) => end === 0 ? new LineRange(start + 1, start + 1) : new LineRange(start, end + 1);

const format = (changes: readonly DetailedLineRangeMapping[]) => changes.map(change => [`${change}`, change.innerChanges?.join(' ') ?? null]);
