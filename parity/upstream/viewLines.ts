import './browserStandIns.js';
import { EditorOption, editorOptionsRegistry, IComputedEditorOptions } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { FontInfo } from '../../upstream/src/vs/editor/common/config/fontInfo.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { IVisibleLine, VisibleLinesCollection } from '../../upstream/src/vs/editor/browser/view/viewLayer.js';
import { ViewLines } from '../../upstream/src/vs/editor/browser/viewParts/viewLines/viewLines.js';
import { ViewportData } from '../../upstream/src/vs/editor/common/viewLayout/viewLinesViewportData.js';
import { Viewport } from '../../upstream/src/vs/editor/common/viewModel.js';
import { ViewContext } from '../../upstream/src/vs/editor/common/viewModel/viewContext.js';

interface Input {
	settings: Record<string, unknown>;
	lineHeight: number;
	/** Where the view is: top, left, width, height. */
	viewport: [number, number, number, number];
	source: string;
	minimal: boolean;
	type: number;
	/** The places of the characters in their lines, one for each selection. */
	boxes: [number, number][];
	/** Lines and columns. With `isRange` there is one. */
	ranges: [number, number, number, number][];
	isRange: boolean;
	operations: [string, number, number][];
}

function compute(input: Input): IComputedEditorOptions {
	const values: unknown[] = [];
	const options = { get: (id: EditorOption) => values[id] } as unknown as IComputedEditorOptions;
	const environment = {
		memory: null, outerWidth: input.viewport[2], outerHeight: input.viewport[3],
		fontInfo: { lineHeight: input.lineHeight, typicalHalfwidthCharacterWidth: 8, maxDigitWidth: 8 } as FontInfo,
		extraEditorClassName: '', isDominatedByLongLines: false, viewLineCount: 1, lineNumbersDigitCount: 1,
		emptySelectionClipboard: true, pixelRatio: 1, tabFocusMode: false, inputMode: 'insert' as const,
		accessibilitySupport: 0, glyphMarginDecorationLaneCount: 1, editContextSupported: true,
	};
	for (const option of editorOptionsRegistry) {
		values[option.id] = (option as any).compute(environment, options, option.validate((input.settings as any)[option.name]));
	}
	return options;
}

function reveal(input: Input): unknown {
	const options = compute(input);
	const viewport = new Viewport(...input.viewport);
	const { lineHeight } = input;
	const lines = Object.assign(Object.create(ViewLines.prototype), {
		_context: {
			configuration: { options },
			viewLayout: { getVerticalOffsetForLineNumber: (line: number) => (line - 1) * lineHeight, getCurrentViewport: () => viewport },
		},
		_lineHeight: options.get(EditorOption.lineHeight),
		_cursorSurroundingLines: options.get(EditorOption.cursorSurroundingLines),
		_cursorSurroundingLinesStyle: options.get(EditorOption.cursorSurroundingLinesStyle),
		_stickyScrollEnabled: options.get(EditorOption.stickyScroll).enabled,
		_maxNumberStickyLines: options.get(EditorOption.stickyScroll).maxLineCount,
		_revealHorizontalRightPadding: options.get(EditorOption.revealHorizontalRightPadding),
	});
	const ranges = input.ranges.map(range => new Range(...range));
	const selections = input.ranges.map(range => new Selection(...range));
	const top = lines._computeScrollTopToRevealRange(viewport, input.source, input.minimal, input.isRange ? ranges[0] : null, input.isRange ? null : selections, input.type);
	const request = input.isRange
		? { type: 'range', minimalReveal: input.minimal, lineNumber: 0, startColumn: 0, endColumn: 0 }
		: { type: 'selections', minimalReveal: input.minimal, selections: input.boxes.map((_, i) => new Selection(i, 1, i, 1)) };
	const left = lines._computeScrollLeftToRevealCore(request, (line: number) => ({ startX: input.boxes[line][0], endX: input.boxes[line][1] }), () => false);
	return [
		// Nothing is above the first line, but upstream says so with this number too.
		top === -1 ? null : top,
		left ? [left.scrollLeft, left.maxHorizontalOffset] : null,
	];
}

function visibleLines(operations: Input['operations']): unknown {
	const { document } = globalThis;
	globalThis.document = window.document;
	try {
		return changeLines(operations);
	} finally {
		globalThis.document = document;
	}
}

function changeLines(operations: Input['operations']): unknown {
	let next = 0;
	const changed = new Set<number>();
	class Line implements IVisibleLine {
		readonly id = next++;
		getDomNode() { return { remove() { } } as unknown as HTMLElement; }
		setDomNode() { }
		renderLine() { return false; }
		layoutLine() { }
		onContentChanged() { changed.add(this.id); }
		onTokensChanged() { changed.add(this.id); }
	}
	const lines = new VisibleLinesCollection<Line>(
		{ viewLayout: { getLineHeightForLineNumber: () => 20 } } as unknown as ViewContext, { createLine: () => new Line() });
	const ids = () => {
		const result: number[] = [];
		for (let line = lines.getStartLineNumber(); line <= lines.getEndLineNumber(); line++) {
			result.push(lines.getVisibleLine(line).id);
		}
		return result;
	};
	return operations.map(([name, from, to]) => {
		const before = ids();
		const event = { fromLineNumber: from, toLineNumber: to, count: to - from + 1, ranges: [{ fromLineNumber: from, toLineNumber: to }] };
		let result = false;
		switch (name) {
			case 'show': lines.renderLines({ startLineNumber: from, endLineNumber: to, relativeVerticalOffset: [] } as unknown as ViewportData); break;
			case 'deleted': lines.onLinesDeleted(event as any); break;
			case 'inserted': lines.onLinesInserted(event as any); break;
			case 'changed': result = lines.onLinesChanged(event as any); break;
			case 'tokens': result = lines.onTokensChanged(event as any); break;
		}
		const after = ids();
		const removed = before.filter(id => !after.includes(id)).sort((a, b) => a - b);
		return [result, lines.getStartLineNumber(), after, removed, [...changed].sort((a, b) => a - b)];
	});
}

export function viewLines(input: Input): unknown {
	return [reveal(input), visibleLines(input.operations)];
}
