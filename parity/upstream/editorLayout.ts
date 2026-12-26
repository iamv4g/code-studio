import { migrateOptions } from '../../upstream/src/vs/editor/browser/config/migrateOptions.js';
import { ComputeOptionsMemory, EditorOption, EditorOptions, FindComputedEditorOptionValueById, IComputedEditorOptions, IEnvironmentalOptions, RenderLineNumbersType } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { FontInfo } from '../../upstream/src/vs/editor/common/config/fontInfo.js';

interface Environment {
	width: number;
	height: number;
	pixelRatio: number;
	lineHeight: number;
	typicalWidth: number;
	maxDigitWidth: number;
	support: number;
	longLines: boolean;
	lines: number;
	digits: number;
	lanes: number;
}

interface Input {
	settings: Record<string, unknown>;
	update: Record<string, unknown> | null;
	hasMemory: boolean;
	environments: Environment[];
}

const editorOptions = [
	EditorOptions.accessibilitySupport,
	EditorOptions.folding,
	EditorOptions.glyphMargin,
	EditorOptions.lineDecorationsWidth,
	EditorOptions.lineNumbers,
	EditorOptions.lineNumbersMinChars,
	EditorOptions.minimap,
	EditorOptions.padding,
	EditorOptions.scrollbar,
	EditorOptions.scrollBeyondLastLine,
	EditorOptions.showFoldingControls,
	EditorOptions.wordWrap,
	EditorOptions.wordWrapColumn,
	EditorOptions.wordWrapIndicator,
	EditorOptions.wordWrapOverride1,
	EditorOptions.wordWrapOverride2,
	EditorOptions.layoutInfo,
];

class Options implements IComputedEditorOptions {
	private readonly _values = new Map<EditorOption, unknown>();

	constructor(settings: Record<string, unknown>, env: IEnvironmentalOptions) {
		for (const option of editorOptions) {
			const validated = option.validate(settings[option.name]);
			this._values.set(option.id, (option.compute as (env: IEnvironmentalOptions, options: IComputedEditorOptions, value: unknown) => unknown)(env, this, validated));
		}
	}

	get<T extends EditorOption>(id: T): FindComputedEditorOptionValueById<T> {
		if (!this._values.has(id)) {
			throw new Error(`The option ${id} is not computed`);
		}
		return this._values.get(id) as FindComputedEditorOptionValueById<T>;
	}
}

export function editorLayout(input: Input): unknown {
	const memory = input.hasMemory ? new ComputeOptionsMemory() : null;
	// As `EditorConfiguration.updateOptions`. It changes the objects of the settings.
	const settings = structuredClone(input.settings);
	migrateOptions(settings);
	const update = structuredClone(input.update);
	if (update) {
		migrateOptions(update);
	}
	for (const option of editorOptions) {
		if (update && option.name in update) {
			const applyUpdate = option.applyUpdate as (value: unknown, update: unknown) => { newValue: unknown };
			settings[option.name] = applyUpdate.call(option, settings[option.name], update[option.name]).newValue;
		}
	}
	return input.environments.map(env => describe(new Options(settings, {
		memory,
		outerWidth: env.width,
		outerHeight: env.height,
		fontInfo: {
			lineHeight: env.lineHeight,
			typicalHalfwidthCharacterWidth: env.typicalWidth,
			maxDigitWidth: env.maxDigitWidth,
		} as FontInfo,
		extraEditorClassName: '',
		isDominatedByLongLines: env.longLines,
		viewLineCount: env.lines,
		lineNumbersDigitCount: env.digits,
		emptySelectionClipboard: true,
		pixelRatio: env.pixelRatio,
		tabFocusMode: false,
		inputMode: 'insert',
		accessibilitySupport: env.support,
		glyphMarginDecorationLaneCount: env.lanes,
		editContextSupported: false,
	})));
}

/** With a font without a width all columns fit, and upstream has `Infinity`. In no room at all it has `NaN`, the port 1. */
const column = (value: number) => Number.isNaN(value) ? 1 : value < 2 ** 30 - 1 ? value : 'all';

function describe(options: Options): unknown {
	const minimap = options.get(EditorOption.minimap);
	const padding = options.get(EditorOption.padding);
	const scrollbar = options.get(EditorOption.scrollbar);
	const lineNumbers = options.get(EditorOption.lineNumbers).renderType;
	const layout = options.get(EditorOption.layoutInfo);
	const inMinimap = layout.minimap;
	const ruler = layout.overviewRuler;
	return [
		[
			options.get(EditorOption.accessibilitySupport),
			options.get(EditorOption.folding),
			options.get(EditorOption.glyphMargin),
			options.get(EditorOption.lineDecorationsWidth),
			lineNumbers === RenderLineNumbersType.Off,
			lineNumbers === RenderLineNumbersType.On,
			lineNumbers === RenderLineNumbersType.Relative,
			options.get(EditorOption.lineNumbersMinChars),
			options.get(EditorOption.scrollBeyondLastLine),
			options.get(EditorOption.showFoldingControls),
			options.get(EditorOption.wordWrap),
			options.get(EditorOption.wordWrapColumn),
			options.get(EditorOption.wordWrapIndicator),
			options.get(EditorOption.wordWrapOverride1),
			options.get(EditorOption.wordWrapOverride2),
			padding.top,
			padding.bottom,
		],
		[
			minimap.enabled,
			minimap.side,
			minimap.size,
			minimap.showSlider,
			minimap.renderCharacters,
			minimap.maxColumn,
			minimap.scale,
			scrollbar.arrowSize,
			scrollbar.verticalHasArrows,
			scrollbar.horizontalScrollbarSize,
			scrollbar.verticalScrollbarSize,
		],
		[
			layout.width,
			layout.height,
			layout.glyphMarginLeft,
			layout.glyphMarginWidth,
			layout.glyphMarginDecorationLaneCount,
			layout.lineNumbersLeft,
			layout.lineNumbersWidth,
			layout.decorationsLeft,
			layout.decorationsWidth,
			layout.contentLeft,
			layout.contentWidth,
			column(layout.viewportColumn),
			layout.isWordWrapMinified,
			layout.isViewportWrapping,
			column(layout.wrappingColumn),
			layout.verticalScrollbarWidth,
			layout.horizontalScrollbarHeight,
			ruler.top,
			ruler.width,
			ruler.height,
			ruler.right,
		],
		[
			inMinimap.renderMinimap,
			inMinimap.minimapLeft,
			inMinimap.minimapWidth,
			inMinimap.minimapHeightIsEditorHeight,
			inMinimap.minimapIsSampling,
			inMinimap.minimapScale,
			inMinimap.minimapLineHeight,
			inMinimap.minimapCanvasInnerWidth,
			inMinimap.minimapCanvasInnerHeight,
			inMinimap.minimapCanvasOuterWidth,
			inMinimap.minimapCanvasOuterHeight,
		],
	];
}
