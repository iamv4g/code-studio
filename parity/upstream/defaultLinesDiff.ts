import { registerHooks } from 'node:module';
import { errorHandler, setUnexpectedErrorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { DefaultLinesDiffComputer } from '../../upstream/src/vs/editor/common/diff/defaultLinesDiffComputer/defaultLinesDiffComputer.js';
import { ExternalLinesDiffComputer } from '../../upstream/src/vs/editor/common/diff/externalLinesDiffComputer.js';
import { LinesDiff } from '../../upstream/src/vs/editor/common/diff/linesDiffComputer.js';
import { DetailedLineRangeMapping } from '../../upstream/src/vs/editor/common/diff/rangeMapping.js';
import { verifyLinesDiff } from '../../upstream/src/vs/editor/common/diff/verifyLinesDiff.js';
import { withLargeArrays } from './diffAlgorithms.js';

// The TypeScript of the package gives an empty sub-word for a capital letter, as upstream does, and its wasm does
// not, see port/notes/diff.md. It gets the correction that linesSliceCharSequence.ts gives upstream.
registerHooks({
	load(url, context, nextLoad) {
		const loaded = nextLoad(url, context);
		if (!url.endsWith('/@vscode/diff/dist/api.js')) {
			return loaded;
		}
		const source = String(loaded.source);
		const parts = source.split(/(?<=\n    findSubWordContaining\(offset\) \{[^]*?let end = offset);/);
		if (parts.length !== 2) {
			throw new Error('The function findSubWordContaining of the package looks different');
		}
		return { ...loaded, source: parts.join(' + 1;') };
	},
});
const { createDiffComputer } = await import('@vscode/diff');
const typeScript = new ExternalLinesDiffComputer(await createDiffComputer());
// The one that VS Code uses, unless it cannot load it.
const wasm = new ExternalLinesDiffComputer(await createDiffComputer({ useWasm: true }));

// On ARM the logarithm of V8 has another last bit for some numbers than on Intel, which decides
// between two diffs of `advanced` now and then. The port has the values of Intel everywhere, see
// port/notes/diff.md. These are all such numbers up to 10000.
if (process.arch === 'arm64') {
	const log = Math.log;
	const onIntel = new Map([
		[14, 2.6390573296152584], [196, 5.278114659230518], [835, 6.727431724850856],
		[2486, 7.818430272070657], [2519, 7.831617276352611],
	]);
	Math.log = value => onIntel.get(value) ?? log(value);
}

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
	return countErrors(() => withLargeArrays(() => {
		const { diff, rawChanges } = computer.computeDiffWithRawChanges(original, modified, options);
		return [
			result(diff),
			...[false, true].map(isStrict => verifyLinesDiff(diff, original, modified, !isStrict)),
			rawChanges.join(' '),
			result(computer.computeDiff(original, modified, options)),
		];
	}));
}

/**
 * Compares with the wasm of the package. It misses equal elements as upstream does, but its arrays
 * cannot be made large. Where that shows, this compares with the TypeScript of the package, which
 * throws for some changes that overlap. The wasm joins them.
 */
export function packageLinesDiff({ original, modified, ...others }: Input): unknown {
	const compute = (computer: ExternalLinesDiffComputer, maxComputationTimeMs = 0) =>
		result(computer.computeDiff(original, modified, { ...others, maxComputationTimeMs }));
	const computeOrNull = () => {
		try {
			return compute(typeScript);
		} catch {
			return null;
		}
	};
	const small = countErrors(computeOrNull);
	const large = countErrors(() => withLargeArrays(computeOrNull));
	return [
		JSON.stringify(small) === JSON.stringify(large) ? countErrors(() => compute(wasm)) : large,
		countErrors(() => withExpiredTime(() => compute(typeScript, 1))),
	];
}

/** A clock that has moved on each time it is asked. */
function withExpiredTime<T>(body: () => T): T {
	const now = Date.now;
	let time = 0;
	Date.now = () => time += 10;
	try {
		return body();
	} finally {
		Date.now = now;
	}
}

/** The result of `body`, and how often it reports an error. */
export function countErrors(body: () => unknown): unknown {
	let errors = 0;
	const previousHandler = errorHandler.getUnexpectedErrorHandler();
	setUnexpectedErrorHandler(() => { errors++; });
	try {
		return [body(), errors];
	} finally {
		setUnexpectedErrorHandler(previousHandler);
	}
}

const result = (diff: LinesDiff) => [
	diff.hitTimeout,
	changes(diff.changes),
	...diff.moves.map(move => [`${move.lineRangeMapping}`, changes(move.changes)]),
];

const changes = (changes: readonly DetailedLineRangeMapping[]) => changes.map(change => [`${change}`, change.innerChanges!.join(' ')]);
