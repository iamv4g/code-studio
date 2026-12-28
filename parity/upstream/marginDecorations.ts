import './browserStandIns.js';
import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { Event } from '../../upstream/src/vs/base/common/event.js';
import { IViewLines, RenderingContext } from '../../upstream/src/vs/editor/browser/view/renderingContext.js';
import { View } from '../../upstream/src/vs/editor/browser/view.js';
import { GlyphMarginWidgets } from '../../upstream/src/vs/editor/browser/viewParts/glyphMargin/glyphMargin.js';
import { LinesDecorationsOverlay } from '../../upstream/src/vs/editor/browser/viewParts/linesDecorations/linesDecorations.js';
import { MarginViewLineDecorationsOverlay } from '../../upstream/src/vs/editor/browser/viewParts/marginDecorations/marginDecorations.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { EditorOptions } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { ScrollType } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { IGlyphMarginLanesModel, IModelDecorationOptions } from '../../upstream/src/vs/editor/common/model.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { ViewportData } from '../../upstream/src/vs/editor/common/viewLayout/viewLinesViewportData.js';
import { MonospaceLineBreaksComputerFactory } from '../../upstream/src/vs/editor/common/viewModel/monospaceLineBreaksComputer.js';
import { ViewContext } from '../../upstream/src/vs/editor/common/viewModel/viewContext.js';
import { ViewModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelImpl.js';
import { IColorTheme, IThemeService } from '../../upstream/src/vs/platform/theme/common/themeService.js';
import { createConfigurations, createModel } from './cursorSetup.js';
import { Configuration, correct } from './viewModel.js';

interface Decoration { from: number; to: number; options: Omit<IModelDecorationOptions, 'description'> }

interface Step {
	kind: 'decorate' | 'edit' | 'undo' | 'hide' | 'configure' | 'scroll' | 'value';
	numbers: number[];
	text: string;
	settings: Record<string, unknown>;
	decorations: Decoration[];
}

interface Input {
	text: string;
	tabSize: number;
	settings: Record<string, unknown>;
	steps: Step[];
}

export function marginDecorations(input: Input): unknown {
	const model = createModel(input.text, createConfigurations({}), { tabSize: input.tabSize });
	const editor = new Editor(model, input);
	const unexpectedErrorHandler = errorHandler.getUnexpectedErrorHandler();
	// An undo can fail next to half of a surrogate pair, see port/notes/model.md.
	errorHandler.setUnexpectedErrorHandler(() => { });
	try {
		return input.steps.map(step => {
			editor.run(step);
			return editor.describe();
		});
	} finally {
		editor.dispose();
		model.dispose();
		errorHandler.setUnexpectedErrorHandler(unexpectedErrorHandler);
	}
}

class Editor {
	private readonly configuration: Configuration;
	private readonly viewModel: ViewModel;
	private readonly overlays: (MarginViewLineDecorationsOverlay | LinesDecorationsOverlay)[];
	private readonly context: ViewContext;
	private readonly glyphs: GlyphMarginWidgets;
	private decorations: string[] = [];

	constructor(private readonly model: TextModel, input: Input) {
		this.configuration = new Configuration(input.settings, () => { });
		const factory = new MonospaceLineBreaksComputerFactory(EditorOptions.wordWrapBreakBeforeCharacters.defaultValue, EditorOptions.wordWrapBreakAfterCharacters.defaultValue);
		const configuration = this.configuration as unknown as IEditorConfiguration;
		this.viewModel = new ViewModel(
			1, configuration, model, factory, factory, () => { throw new Error('No animation'); }, createConfigurations({}),
			{ onDidColorThemeChange: Event.None } as unknown as IThemeService, { setVisibleLines() { } }, { batchChanges: callback => callback() },
		);
		correct(this.viewModel);
		const context = this.context = new ViewContext(configuration, { type: 'dark' } as unknown as IColorTheme, this.viewModel);
		this.glyphs = new GlyphMarginWidgets(context);
		this.overlays = [new MarginViewLineDecorationsOverlay(context), new LinesDecorationsOverlay(context)];
	}

	dispose(): void {
		this.overlays.forEach(overlay => overlay.dispose());
		this.glyphs.dispose();
		this.viewModel.dispose();
	}

	run({ kind, numbers, text, settings, decorations }: Step): void {
		const { model, viewModel } = this;
		const [first, second, third] = numbers;
		const positionAt = (number: number) => model.getPositionAt(number % (model.getValueLength() + 1));
		switch (kind) {
			case 'decorate':
				this.decorations = model.deltaDecorations(this.decorations, decorations.map(({ from, to, options }) => ({
					range: Range.fromPositions(positionAt(from), positionAt(to)),
					options: { description: 'compared', ...options },
				})));
				return;
			case 'edit': {
				const range = Range.fromPositions(positionAt(first), positionAt(second));
				return void model.pushEditOperations(null, [{ range: third % 2 === 0 ? range : Range.fromPositions(range.getStartPosition()), text }], () => null);
			}
			case 'undo': return void model.undo();
			case 'hide': {
				const from = 1 + first % model.getLineCount();
				return void viewModel.setHiddenAreas(third % 3 === 0 ? [] : [new Range(from, 1, from + second % 4, 1)], undefined, true);
			}
			case 'configure':
				// Both have to hide the same lines before all are made anew.
				viewModel.setHiddenAreas(viewModel.getHiddenAreas(), undefined, true);
				return void this.configuration.update(settings, 40 + first % 200, second % 2 === 0 ? 10 + third % 20 : 19);
			case 'scroll': return void viewModel.viewLayout.setScrollPosition({ scrollTop: first % 400 }, ScrollType.Immediate);
			case 'value': return void model.setValue(text);
		}
	}

	/** Which lanes each line of the text has, and how many the margin needs. */
	private computeLanes(): unknown {
		const view = { _context: this.context, _glyphMarginWidgets: this.glyphs };
		const compute = (): IGlyphMarginLanesModel => View.prototype['_computeGlyphMarginLanes'].call(view as unknown as View);
		// A lane that all lines have counts in those above its sign only from the second time on, port/notes/view.md.
		compute();
		const lanes = compute();
		return [lanes.requiredLanes, Array.from({ length: this.model.getLineCount() }, (_, i) => lanes.getLanesAtLine(i + 1))];
	}

	/**
	 * The lanes, and the classes of each line in view: first those over the whole margin, then those beside the number,
	 * then those of each lane that has a sign.
	 */
	describe(): unknown {
		const { viewModel, viewModel: { viewLayout } } = this;
		const lanes = this.computeLanes();
		const data = new ViewportData([], viewLayout.getLinesViewportData(), viewLayout.getWhitespaceViewportData(), viewModel);
		const context = new RenderingContext(viewLayout, data, {} as unknown as IViewLines);
		const { startLineNumber, endLineNumber } = data;
		this.overlays.forEach(overlay => overlay.prepareRender(context));
		this.glyphs.prepareRender(context);
		return [lanes, startLineNumber, ...Array.from({ length: endLineNumber - startLineNumber + 1 }, (_, i) => [
			...this.overlays.map(overlay =>
				[...overlay.render(startLineNumber, startLineNumber + i).matchAll(/class="\w+ ([^"]*)"/g)].map(([, className]) => className)
			),
			this.glyphs['_decorationGlyphsToRender']
				.filter(glyph => glyph.lineNumber === startLineNumber + i)
				.map(glyph => [glyph.laneIndex, glyph.combinedClassName]),
		])];
	}
}
