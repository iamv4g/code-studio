import './browserStandIns.js';
import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { Event } from '../../upstream/src/vs/base/common/event.js';
import { IViewLines, RenderingContext } from '../../upstream/src/vs/editor/browser/view/renderingContext.js';
import { View } from '../../upstream/src/vs/editor/browser/view.js';
import { GlyphMarginWidgets } from '../../upstream/src/vs/editor/browser/viewParts/glyphMargin/glyphMargin.js';
import { LinesDecorationsOverlay } from '../../upstream/src/vs/editor/browser/viewParts/linesDecorations/linesDecorations.js';
import { MarginViewLineDecorationsOverlay } from '../../upstream/src/vs/editor/browser/viewParts/marginDecorations/marginDecorations.js';
import { IGlyphMarginWidget } from '../../upstream/src/vs/editor/browser/editorBrowser.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { EditorOption, EditorOptions } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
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
import { Anchor, followText } from './textSteps.js';
import { Configuration, correct } from './viewModel.js';

/** It belongs to `lineCount` lines from the line of `from` on. */
interface Widget { from: number; lineCount: number; lane: number; zIndex: number }

interface Decoration { from: number; to: number; options: Omit<IModelDecorationOptions, 'description'> }

interface Step {
	kind: 'decorate' | 'widgets' | 'edit' | 'undo' | 'hide' | 'configure' | 'scroll' | 'value';
	numbers: number[];
	text: string;
	settings: Record<string, unknown>;
	decorations: Decoration[];
	widgets: Widget[];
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
	private widgets: { widget: IGlyphMarginWidget; lane: number; zIndex: number; start: Anchor; end: Anchor }[] = [];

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
		// The number of its line is its owner's to correct, which the port does by itself.
		model.onDidChangeContent(event => {
			for (const anchor of event.isEolChange ? [] : this.widgets.flatMap(({ start, end }) => [start, end])) {
				followText(anchor, event, model);
				if (event.isFlush && anchor.isBehindLine) {
					// The new line can have another end.
					anchor.column = Number.MAX_SAFE_INTEGER;
				}
				this.validate(anchor);
			}
		});
	}

	dispose(): void {
		this.overlays.forEach(overlay => overlay.dispose());
		this.glyphs.dispose();
		this.viewModel.dispose();
	}

	private validate(anchor: Anchor): void {
		({ lineNumber: anchor.line, column: anchor.column } = this.model.validatePosition({ lineNumber: anchor.line, column: anchor.column }));
	}

	private showWidgets(widgets: Widget[]): void {
		this.widgets.forEach(({ widget }) => this.glyphs.removeWidget(widget));
		this.widgets = widgets.map(({ from, lineCount, lane, zIndex }, i) => {
			const line = 1 + from % this.model.getLineCount();
			const widget: IGlyphMarginWidget = {
				getId: () => `widget ${i}`,
				// Not of the document, which is that of the scenario before.
				getDomNode: () => ({ style: {}, setAttribute() { }, remove() { } }) as unknown as HTMLElement,
				getPosition: () => ({ lane, zIndex, range: new Range(1, 1, 1, 1) }),
			};
			this.glyphs.addWidget(widget);
			const start = { line, column: 1, isBehindLine: false, isForLine: true };
			// One of a single line stays with that line.
			const end = lineCount === 1 ? { ...start } : { line: line + lineCount - 1, column: Number.MAX_SAFE_INTEGER, isBehindLine: true };
			this.validate(start);
			this.validate(end);
			return { widget, lane, zIndex, start, end };
		});
	}

	/** Upstream shows one at a folded line beside the line above. The port only looks at those that are seen, see port/notes/view.md. */
	private placeWidgets(onlyVisible: boolean): void {
		for (const { widget, lane, zIndex, start, end } of this.widgets) {
			// When all its lines are deleted, the one that comes in their place is its line.
			const last = Math.max(start.line, end.line);
			const lines = Array.from({ length: last - start.line + 1 }, (_, i) => start.line + i)
				.filter(line => !onlyVisible || this.viewModel.coordinatesConverter.modelPositionIsVisible(new Position(line, 1)));
			const range = lines.length === 0 ? new Range(0, 0, 0, 0) : new Range(lines[0], 1, last, 1);
			this.glyphs.setWidgetPosition(widget, { lane, zIndex, range });
			(this.glyphs['_widgets'][widget.getId()] as { isFolded?: boolean }).isFolded = lines.length === 0;
		}
	}

	run({ kind, numbers, text, settings, decorations, widgets }: Step): void {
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
			case 'widgets': return this.showWidgets(widgets);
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
	 * then those of each lane that has a sign. Before that the line and the lane of each widget that is seen.
	 */
	describe(): unknown {
		const { viewModel, viewModel: { viewLayout } } = this;
		this.placeWidgets(false);
		const lanes = this.computeLanes();
		this.placeWidgets(true);
		const data = new ViewportData([], viewLayout.getLinesViewportData(), viewLayout.getWhitespaceViewportData(), viewModel);
		const context = new RenderingContext(viewLayout, data, {} as unknown as IViewLines);
		const { startLineNumber, endLineNumber } = data;
		this.overlays.forEach(overlay => overlay.prepareRender(context));
		const all = this.glyphs['_widgets'];
		const inView = Object.fromEntries(Object.entries(all).filter(([, widget]) => !(widget as { isFolded?: boolean }).isFolded));
		this.glyphs['_widgets'] = inView;
		this.glyphs.prepareRender(context);
		this.glyphs['_widgets'] = all;
		const hasMargin = this.configuration.options.get(EditorOption.glyphMargin);
		const widgets = Object.entries(inView)
			.flatMap(([id, { renderInfo }]) => renderInfo && hasMargin ? [[renderInfo.lineNumber, renderInfo.laneIndex, id]] : []);
		return [lanes, widgets, startLineNumber, ...Array.from({ length: endLineNumber - startLineNumber + 1 }, (_, i) => [
			...this.overlays.map(overlay =>
				[...overlay.render(startLineNumber, startLineNumber + i).matchAll(/class="\w+ ([^"]*)"/g)].map(([, className]) => className)
			),
			this.glyphs['_decorationGlyphsToRender']
				.filter(glyph => glyph.lineNumber === startLineNumber + i)
				.map(glyph => [glyph.laneIndex, glyph.combinedClassName]),
		])];
	}
}
