import './browserStandIns.js';
import { Color } from '../../upstream/src/vs/base/common/color.js';
import { RestrictedRenderingContext } from '../../upstream/src/vs/editor/browser/view/renderingContext.js';
import { DecorationsOverviewRuler } from '../../upstream/src/vs/editor/browser/viewParts/overviewRuler/decorationsOverviewRuler.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { ViewCursorStateChangedEvent } from '../../upstream/src/vs/editor/common/viewEvents.js';
import { ViewContext } from '../../upstream/src/vs/editor/common/viewModel/viewContext.js';
import { IColorTheme } from '../../upstream/src/vs/platform/theme/common/themeService.js';
import { createConfigurations, createModel, createViewModel } from './cursorSetup.js';

interface Input {
	text: string;
	settings: Record<string, unknown>;
	width: number;
	height: number;
	pixelRatio: number;
	colors: Record<string, string>;
	decorations: { offsets: number[]; color: string; lane: number; zIndex: number }[];
	zones: [line: number, height: number][];
	hidden: number[] | null;
	cursors: number[];
}

/** What is painted in the ruler: the color, the place and the size of each mark. */
export function overviewMarks(input: Input): unknown {
	const configurations = createConfigurations({});
	const model = createModel(input.text, configurations);
	const { configuration, viewModel } = createViewModel(model, input.settings, configurations);
	const { options } = configuration;
	const resized = {
		...configuration,
		options: {
			get: (id: EditorOption) => id === EditorOption.pixelRatio ? input.pixelRatio
				: id === EditorOption.layoutInfo ? { ...options.get(id) as object, overviewRuler: { top: 0, right: 0, width: input.width, height: input.height } }
					: options.get(id),
		},
	} as unknown as IEditorConfiguration;
	const theme = {
		type: 'dark',
		getColor: (id: string) => id in input.colors ? Color.fromHex(input.colors[id]) : undefined,
	} as unknown as IColorTheme;

	const painted: unknown[] = [];
	const canvas = {
		fillStyle: '',
		fillRect(...box: number[]) { painted.push([this.fillStyle, ...box]); },
		clearRect() { }, beginPath() { }, moveTo() { }, lineTo() { }, stroke() { },
	};
	const { document } = globalThis;
	globalThis.document = { createElement: () => ({ style: {}, setAttribute() { }, getContext: () => canvas }) } as unknown as Document;
	const ruler = new DecorationsOverviewRuler(new ViewContext(resized, theme, viewModel));
	try {
		const positionAt = (offset: number) => model.getPositionAt(offset % (model.getValueLength() + 1));
		model.deltaDecorations([], input.decorations.map(({ offsets, color, lane, zIndex }) => ({
			range: Range.fromPositions(positionAt(offsets[0]), positionAt(offsets[0] + offsets[1])),
			options: { description: 'compared', zIndex, overviewRuler: { color: { id: color }, position: lane } },
		})));
		if (input.hidden) {
			const [from, to] = input.hidden.map(line => 1 + line % model.getLineCount()).sort((a, b) => a - b);
			viewModel.setHiddenAreas([new Range(from, 1, to, 1)]);
		}
		viewModel.changeWhitespace(accessor => input.zones.forEach(([line, height]) => accessor.insertWhitespace(line % (viewModel.getLineCount() + 1), 0, height, 0)));
		const selections = input.cursors.map(offset => Selection.fromPositions(viewModel.coordinatesConverter.convertModelPositionToViewPosition(positionAt(offset))));
		ruler.onCursorStateChanged(new ViewCursorStateChangedEvent(selections, selections, CursorChangeReason.NotSet));
		ruler.render(undefined as unknown as RestrictedRenderingContext);
		return painted;
	} finally {
		ruler.dispose();
		globalThis.document = document;
		viewModel.dispose();
		model.dispose();
	}
}
