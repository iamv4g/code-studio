import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { LineRange } from '../../upstream/src/vs/editor/common/core/ranges/lineRange.js';
import { ArrayText } from '../../upstream/src/vs/editor/common/core/text/abstractText.js';
import { MovedText } from '../../upstream/src/vs/editor/common/diff/linesDiffComputer.js';
import { DetailedLineRangeMapping, getLineRangeMapping, LineRangeMapping, lineRangeMappingFromChange, lineRangeMappingFromRangeMappings, lineRangeMappingToChange, RangeMapping } from '../../upstream/src/vs/editor/common/diff/rangeMapping.js';
import { attempt } from './attempt.js';

type Four = [number, number, number, number];

interface Input {
	original: string[];
	modified: string[];
	changes: [Four, Four][];
	shuffled: boolean;
	mappings: Four[];
	clip: Four;
}

export function lineRangeMapping(input: Input): unknown {
	const { original, modified, clip: [a, b, c, d] } = input;
	const originalText = new ArrayText(original);
	const modifiedText = new ArrayText(modified);

	const changes = input.changes.map(([from, to]) => new RangeMapping(new Range(...from), new Range(...to)));
	if (input.shuffled) {
		changes.reverse();
	}

	const mappings = input.mappings.map(([a, b, c, d]) => new LineRangeMapping(new LineRange(a, b), new LineRange(c, d)));

	const errors: string[] = [];
	const previousHandler = errorHandler.getUnexpectedErrorHandler();
	errorHandler.setUnexpectedErrorHandler(error => errors.push(error.message));
	try {
		return [
			changes.map(change => [
				`${change}`,
				`${change.flip()}`,
				detailed(getLineRangeMapping(change, originalText, modifiedText)),
				change.toTextEdit(modifiedText).toString(),
			]),
			attempt(() => RangeMapping.assertSorted(changes)),
			attempt(() => detailed(DetailedLineRangeMapping.fromRangeMappings(changes))),
			...[false, true].flatMap(dontAssertStartLine => [attempt(() => {
				const result = lineRangeMappingFromRangeMappings(changes, originalText, modifiedText, dontAssertStartLine);
				const move = new MovedText(new LineRangeMapping(new LineRange(a, b), new LineRange(c, d)), result);
				return [
					result.map(detailed),
					result.map(mapping => detailed(mapping.flip())),
					`${move.flip().lineRangeMapping}`,
					move.flip().changes.map(detailed),
					DetailedLineRangeMapping.toTextEdit(
						[...result, new DetailedLineRangeMapping(new LineRange(a, b), new LineRange(c, d), undefined)],
						modifiedText,
					).replacements.map(replacement => `${replacement}`),
				];
			}), errors.length]),
			errors,
			...mappings.map(mapping => [
				`${mapping}`,
				`${mapping.flip()}`,
				`${mapping.join(mappings[0])}`,
				attempt(() => `${mapping.toRangeMapping()}`),
				attempt(() => `${mapping.toRangeMapping2(original, modified)}`),
				attempt(() => detailed(new DetailedLineRangeMapping(mapping.original, mapping.modified, undefined).withInnerChangesFromLineRanges())),
				Object.values(lineRangeMappingToChange(mapping)),
				`${lineRangeMappingFromChange(lineRangeMappingToChange(mapping))}`,
			]),
			attempt(() => LineRangeMapping.inverse(mappings, original.length, modified.length).join(' ')),
			LineRangeMapping.clip(mappings, new LineRange(a, b), new LineRange(c, d)).join(' '),
		];
	} finally {
		errorHandler.setUnexpectedErrorHandler(previousHandler);
	}
}

function detailed(mapping: DetailedLineRangeMapping): unknown {
	return [`${mapping}`, mapping.innerChanges?.join(' ') ?? null];
}
