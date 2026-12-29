import './browserStandIns.js';
import { RenderingContext } from '../../upstream/src/vs/editor/browser/view/renderingContext.js';
import { BlockDecorations } from '../../upstream/src/vs/editor/browser/viewParts/blockDecorations/blockDecorations.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { ViewContext } from '../../upstream/src/vs/editor/common/viewModel/viewContext.js';
import { IColorTheme } from '../../upstream/src/vs/platform/theme/common/themeService.js';
import { createConfigurations, createModel, createViewModel } from './cursorSetup.js';

interface Input {
	text: string;
	settings: Record<string, unknown>;
	decorations: { offsets: number[]; isAfterEnd: boolean; doesNotCollapse: boolean; padding: [number, number, number, number] | null }[];
	zones: [line: number, height: number][];
	hidden: number[] | null;
}

/** Each block with its place from the corner of the text, and how far it goes beyond the right side. */
export function blockDecorations(input: Input): unknown {
	const configurations = createConfigurations({});
	const model = createModel(input.text, configurations);
	const { configuration, viewModel } = createViewModel(model, input.settings, configurations);
	const elements: { className: string; style: Record<string, string> }[] = [];
	const { document } = globalThis;
	globalThis.document = {
		createElement: () => {
			const element = { className: '', style: {}, setAttribute() { }, appendChild() { }, remove() { } };
			elements.push(element);
			return element;
		},
	} as unknown as Document;
	const blocks = new BlockDecorations(new ViewContext(configuration, { type: 'dark' } as unknown as IColorTheme, viewModel));
	try {
		const positionAt = (offset: number) => model.getPositionAt(offset % (model.getValueLength() + 1));
		model.deltaDecorations([], input.decorations.map(({ offsets, isAfterEnd, doesNotCollapse, padding }, i) => ({
			range: Range.fromPositions(positionAt(offsets[0]), positionAt(offsets[0] + offsets[1])),
			options: { description: 'compared', blockClassName: `block${i}`, blockIsAfterEnd: isAfterEnd, blockDoesNotCollapse: doesNotCollapse, blockPadding: padding },
		})));
		if (input.hidden) {
			const [from, to] = input.hidden.map(line => 1 + line % model.getLineCount()).sort((a, b) => a - b);
			viewModel.setHiddenAreas([new Range(from, 1, to, 1)]);
		}
		viewModel.changeWhitespace(accessor => input.zones.forEach(([line, height]) => accessor.insertWhitespace(line % (viewModel.getLineCount() + 1), 0, height, 0)));
		const { viewLayout } = viewModel;
		const lastLine = viewModel.getLineCount();
		const context = {
			scrollTop: 0,
			getDecorationsInViewport: () => viewModel.getDecorationsInViewport(new Range(1, 1, lastLine, viewModel.getLineMaxColumn(lastLine))),
			getVerticalOffsetForLineNumber: (line: number, withZones: boolean) => viewLayout.getVerticalOffsetForLineNumber(line, withZones),
			getVerticalOffsetAfterLineNumber: (line: number, withZones: boolean) => viewLayout.getVerticalOffsetAfterLineNumber(line, withZones),
		} as unknown as RenderingContext;
		const { left: start, width: usual } = (() => {
			const { contentLeft, contentWidth, verticalScrollbarWidth } = (blocks as unknown as { _context: ViewContext })._context.configuration.options.get(EditorOption.layoutInfo);
			return { left: contentLeft, width: contentWidth - verticalScrollbarWidth };
		})();
		blocks.render(context);
		return elements
			.filter(({ className }) => className.startsWith('blockDecorations-block'))
			.map(({ className, style }) => {
				const [left, top, width, height] = [style.left, style.top, style.width, style.height].map(parseFloat);
				return [className.split(' ')[1], left - start, left + width - start - usual, top, height];
			});
	} finally {
		blocks.dispose();
		globalThis.document = document;
		viewModel.dispose();
		model.dispose();
	}
}
