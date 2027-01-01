import './browserStandIns.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { FoldingMarkers } from '../../upstream/src/vs/editor/common/languages/languageConfiguration.js';
import { toSelectedLines } from '../../upstream/src/vs/editor/contrib/folding/browser/folding.js';
import { FoldingRegions, FoldRange } from '../../upstream/src/vs/editor/contrib/folding/browser/foldingRanges.js';
import { computeRanges } from '../../upstream/src/vs/editor/contrib/folding/browser/indentRangeProvider.js';
import { createTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';

type Region = [number, number, string | null, boolean, number];

interface Input {
	lines: string[];
	tabSize: number;
	offSide: boolean;
	markers: number;
	limit: number;
	edits: [[number, number, number, number], string][][];
	found: Region[];
	kept: Region[];
	lineCount: number;
	cursors: number[];
}

const markers: (FoldingMarkers | undefined)[] = [
	undefined,
	{ start: /^\s*#region/, end: /^\s*#endregion/ },
	{ start: /^\s*#region/i, end: /^\s*#endregion/i },
	{ start: /^\s*#region/i, end: /^\s*#endregion/ },
];

function describe(regions: FoldingRegions, lineCount: number): unknown {
	const lines: number[] = [];
	for (let line = 0; line <= lineCount + 1; line++) {
		lines.push(regions.findRange(line));
	}
	return [regions.toString(), Array.from({ length: regions.length }, (_, i) => [regions.getParentIndex(i), regions.getType(i) ?? null]), lines];
}

export function foldingRegions(input: Input): unknown {
	const model = createTextModel(input.lines.join('\n'), undefined, { tabSize: input.tabSize });
	const compute = () => {
		let report: unknown;
		const regions = computeRanges(model, input.offSide, markers[input.markers], { limit: input.limit, update: (computed, limited) => report = [computed, limited === false ? null : limited] });
		return [describe(regions, model.getLineCount()), report];
	};
	const results: unknown[] = [compute()];
	for (const edits of input.edits) {
		model.pushEditOperations(null, edits.filter(([range]) => range[2] <= model.getLineCount()).map(([range, text]) => ({ range: new Range(...range), text })), () => null);
		results.push(compute());
	}
	model.dispose();
	const toRegions = (regions: Region[]) => FoldingRegions.fromFoldRanges(regions.map(([startLineNumber, endLineNumber, type, isCollapsed, source]) => ({ startLineNumber, endLineNumber, type: type ?? undefined, isCollapsed, source } as FoldRange)));
	const merged = FoldingRegions.sanitizeAndMerge(toRegions(input.found), toRegions(input.kept), input.lineCount, toSelectedLines(input.cursors.map(line => new Selection(line, 1, line, 1))));
	return [results, describe(FoldingRegions.fromFoldRanges(merged), input.lineCount)];
}
