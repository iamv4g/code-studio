import { IDiffChange, ISequence, LcsDiff, stringDiff, StringDiffSequence } from '../../upstream/src/vs/base/common/diff/diff.js';
import { DiffChange } from '../../upstream/src/vs/base/common/diff/diffChange.js';

interface Input {
	original: string[];
	modified: string[];
	isLines: boolean;
	isStrict: boolean;
	rounds: number | null;
}

export function lcsDiff({ original, modified, isLines, isStrict, rounds }: Input): unknown {
	const sequence = (elements: string[]): ISequence => isLines
		? { getElements: () => elements.map(line => line.replace(/^[ \t]+|[ \t]+$/g, '')), ...isStrict && { getStrictElement: (index: number) => elements[index] } }
		: new StringDiffSequence(elements.join(''));
	return [
		...[false, true].map(pretty => {
			const matches: unknown[] = [];
			const diff = new LcsDiff(sequence(original), sequence(modified), rounds === null ? null : (furthest, matchLength) => {
				matchLength = Math.floor(matchLength);
				matches.push(matchLength === 0 ? 0 : [furthest, matchLength]);
				return matches.length <= rounds;
			});
			const { quitEarly, changes } = diff.ComputeDiff(pretty);
			return [quitEarly, matches, format(changes)];
		}),
		...isLines ? [] : [false, true].map(pretty => format(stringDiff(original.join(''), modified.join(''), pretty))),
	];
}

// When the caller ends the search in the first round of a part at the start of the sequences,
// upstream goes back from the point (0, 0), which no way has reached, and gives changes that do not
// lead to the modified sequence. It tells the caller half an equal element then. This gives the
// whole part as changed, as upstream does when there are no equal elements, see port/notes/diff.md.
let hasNoPoint = false;
interface Walk {
	ContinueProcessingPredicate: ((furthest: number, matchLength: number) => boolean) | null;
	ComputeDiff(pretty: boolean): unknown;
	WALKTRACE(...values: unknown[]): DiffChange[];
}
const prototype = LcsDiff.prototype as unknown as Walk;
const computeDiff = prototype.ComputeDiff;
prototype.ComputeDiff = function (pretty) {
	const predicate = this.ContinueProcessingPredicate;
	if (predicate) {
		this.ContinueProcessingPredicate = (furthest, matchLength) => {
			hasNoPoint = matchLength % 1 !== 0;
			return predicate(furthest, matchLength);
		};
	}
	return computeDiff.call(this, pretty);
};
const walkTrace = prototype.WALKTRACE;
prototype.WALKTRACE = function (...values) {
	const [diagonalForwardBase, , , diagonalForwardOffset] = values as number[];
	const originalEnd = values[11] as number;
	const modifiedEnd = values[14] as number;
	const [quitEarly] = values[17] as boolean[];
	if (!quitEarly || !hasNoPoint) {
		return walkTrace.apply(this, values);
	}
	const modifiedStart = modifiedEnd - diagonalForwardBase;
	const originalStart = modifiedStart + diagonalForwardOffset;
	return [new DiffChange(originalStart + 1, originalEnd - originalStart, modifiedStart + 1, modifiedEnd - modifiedStart)];
};

const format = (changes: IDiffChange[]) => changes.map(({ originalStart, originalLength, modifiedStart, modifiedLength }) =>
	`[${originalStart}, ${originalStart + originalLength}) -> [${modifiedStart}, ${modifiedStart + modifiedLength})`).join(' ');
