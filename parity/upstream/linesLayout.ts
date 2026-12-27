import { CustomLineHeightData } from '../../upstream/src/vs/editor/common/viewLayout/lineHeights.js';
import { LinesLayout } from '../../upstream/src/vs/editor/common/viewLayout/linesLayout.js';
import { ViewLayout } from '../../upstream/src/vs/editor/common/viewLayout/viewLayout.js';
import { IViewWhitespaceViewportData } from '../../upstream/src/vs/editor/common/viewModel.js';

type Height = [string, number, number, number];
type SpaceChange = ['remove', number] | ['change', number, number, number] | ['insert', number, number, number, number];
type Operation =
	| ['inserted' | 'deleted' | 'padding', number, number]
	| ['heights', ([string] | Height)[]]
	| ['spaces', SpaceChange[]]
	| ['lineHeight', number]
	| ['flushed', number, Height[]];

interface Input {
	lineCount: number;
	askEvery: number;
	lineHeight: number;
	top: number;
	bottom: number;
	heights: Height[];
	operations: Operation[];
	views: [number, number][];
	lines: number[];
}

/**
 * Makes upstream compute all sums and maxima again from the heights that it has. Where they were right this changes
 * nothing, so that the comparison is still with what upstream computed. port/notes/view_model.md says where they are
 * wrong. Without any correction 1018 of 20000 inputs differ: 226 of those that keep the default height, nearly all of
 * which delete lines or remove a height, and 792 of the 2648 that change it.
 */
export function recompute(layout: LinesLayout): void {
	const manager = layout['_lineHeightsManager'];
	manager.getCustomLineHeights();
	manager['_invalidIndex'] = 0;
	manager['_hasPending'] = true;
}

/**
 * When a line with a height of its own is deleted, but the last deleted line has none, upstream takes the next line
 * with one for a deleted one too. Only then, in 216 of 20000 inputs, the last deleted line gets a height here, for this
 * moment.
 */
export function deleteLines(layout: LinesLayout, from: number, to: number): void {
	const lines = layout.getCustomLineHeights().map(({ lineNumber }) => lineNumber);
	const isWrong = lines.some(line => line >= from && line < to) && !lines.includes(to) && lines.some(line => line > to);
	if (isWrong) {
		layout.changeLineHeights(accessor => accessor.insertOrChangeCustomLineHeight('deleted', to, to, 0));
	}
	layout.onLinesDeleted(from, to);
	if (isWrong) {
		layout.changeLineHeights(accessor => accessor.removeCustomLineHeight('deleted'));
	}
	recompute(layout);
}

/**
 * Upstream leaves the spaces behind deleted lines in the order of those lines until two of them are changed together,
 * although it looks for the place of a new one as if they were sorted. Here they are.
 */
export function keepSpacesSorted(layout: LinesLayout): LinesLayout {
	const { onLinesDeleted } = layout;
	layout.onLinesDeleted = (from, to) => {
		onLinesDeleted.call(layout, from, to);
		layout['_arr'].sort((a, b) => a.afterLineNumber - b.afterLineNumber || a.ordinal - b.ordinal);
		layout['_prefixSumValidIndex'] = -1;
	};
	return layout;
}

/**
 * Upstream computes the width of the text only when a line is measured, so that a zone that is wider than all lines
 * cannot be scrolled into view, and one that is gone leaves its width behind. Here it does so with the zones.
 */
export function useWidthOfSpaces(layout: ViewLayout): void {
	const { changeWhitespace, onHeightMaybeChanged } = layout;
	const lines = keepSpacesSorted(layout['_linesLayout']);
	layout.changeWhitespace = callback => {
		const width = lines.getWhitespaceMinWidth();
		layout.onHeightMaybeChanged = () => lines.getWhitespaceMinWidth() === width ? onHeightMaybeChanged.call(layout) : layout['_updateContentWidth']();
		try {
			return changeWhitespace.call(layout, callback);
		} finally {
			layout.onHeightMaybeChanged = onHeightMaybeChanged;
		}
	};
}

const toHeights = (heights: Height[]) => heights.map(height => new CustomLineHeightData(...height));

export function linesLayout(input: Input): unknown {
	const layout = keepSpacesSorted(new LinesLayout(input.lineCount, input.lineHeight, input.top, input.bottom, toHeights(input.heights)));
	const ids: string[] = [];
	const results: unknown[] = [];
	input.operations.forEach((operation, i) => {
		switch (operation[0]) {
			case 'inserted': layout.onLinesInserted(operation[1], operation[2]); break;
			case 'deleted': deleteLines(layout, operation[1], operation[2]); break;
			case 'heights':
				results.push(layout.changeLineHeights(accessor => {
					for (const change of operation[1]) {
						if (change.length === 1) {
							accessor.removeCustomLineHeight(change[0]);
						} else {
							accessor.insertOrChangeCustomLineHeight(...change);
						}
					}
				}));
				// Upstream can keep the height that a line had, when it has several decorations and one is added or removed.
				recompute(layout);
				break;
			case 'spaces':
				results.push(layout.changeWhitespace(accessor => {
					const count = ids.length;
					for (const change of operation[1]) {
						if (change[0] === 'insert') {
							ids.push(accessor.insertWhitespace(change[1], change[2], change[3], change[4]));
						} else if (count > 0) {
							const id = ids[change[1] % count];
							if (change[0] === 'remove') {
								accessor.removeWhitespace(id);
							} else {
								accessor.changeOneWhitespace(id, change[2], change[3]);
							}
						}
					}
				}));
				break;
			case 'padding': layout.setPadding(operation[1], operation[2]); break;
			case 'lineHeight':
				// Upstream keeps the sums of the old height until the next change.
				layout.setDefaultLineHeight(operation[1]);
				recompute(layout);
				break;
			case 'flushed': layout.onFlushed(operation[1], toHeights(operation[2])); break;
		}
		if (i % input.askEvery === 0) {
			results.push([layout.getLinesTotalHeight(), layout.getVerticalOffsetForLineNumber(input.lines[0]), layout.getWhitespaceMinWidth()]);
		}
	});
	return [
		results,
		describe(layout, ids),
		...input.lines.map(line => describeLine(layout, line)),
		...input.views.map(([part, height]) => describeView(layout, Math.floor(layout.getLinesTotalHeight() * part / 1000), height, ids)),
	];
}

const describe = (layout: LinesLayout, ids: string[]) => [
	layout.getLinesTotalHeight(),
	layout.getWhitespacesTotalHeight(),
	layout.getWhitespaceMinWidth(),
	layout.getWhitespacesCount(),
	...layout.getWhitespaces().map(({ id, afterLineNumber, height }, i) => [
		ids.indexOf(id),
		afterLineNumber,
		height,
		layout.getWhitespacesAccumulatedHeight(i),
		layout.getVerticalOffsetForWhitespaceIndex(i),
	]),
	...layout.getCustomLineHeights().map(({ lineNumber, height }) => [lineNumber, height]),
];

const describeLine = (layout: LinesLayout, line: number) => [
	layout.getLineHeightForLineNumber(line),
	layout.getWhitespaceAccumulatedHeightBeforeLineNumber(line),
	layout.getFirstWhitespaceIndexAfterLineNumber(line),
	...[false, true].flatMap(includeViewZones => [
		layout.getVerticalOffsetForLineNumber(line, includeViewZones),
		layout.getVerticalOffsetAfterLineNumber(line, includeViewZones),
	]),
];

function describeView(layout: LinesLayout, top: number, height: number, ids: string[]): unknown {
	const describeSpace = (data: IViewWhitespaceViewportData | null) => data && [ids.indexOf(data.id), data.afterLineNumber, data.verticalOffset, data.height];
	const data = layout.getLinesViewportData(top, top + height);
	return [
		layout.isAfterLines(top),
		layout.isInTopPadding(top),
		layout.isInBottomPadding(top),
		layout.getLineNumberAtOrAfterVerticalOffset(top),
		layout.getWhitespaceIndexAtOrAfterVerticallOffset(top),
		describeSpace(layout.getWhitespaceAtVerticalOffset(top)),
		layout.getWhitespaceViewportData(top, top + height).map(describeSpace),
		data.bigNumbersDelta,
		data.startLineNumber,
		data.endLineNumber,
		data.relativeVerticalOffset,
		data.centeredLineNumber,
		data.completelyVisibleStartLineNumber,
		data.completelyVisibleEndLineNumber,
		data.lineHeight,
	];
}
