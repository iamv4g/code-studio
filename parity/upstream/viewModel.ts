import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { Emitter } from '../../upstream/src/vs/base/common/event.js';
import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { ConfigurationChangedEvent, EditorOption, EditorOptions, IComputedEditorOptions } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { ScrollType } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { EditorTheme } from '../../upstream/src/vs/editor/common/editorTheme.js';
import { TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { EndOfLinePreference, EndOfLineSequence, IModelDecorationOptions, OverviewRulerLane, TextDirection } from '../../upstream/src/vs/editor/common/model.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { EditSources } from '../../upstream/src/vs/editor/common/textModelEditSource.js';
import { ViewEventHandler } from '../../upstream/src/vs/editor/common/viewEventHandler.js';
import * as view from '../../upstream/src/vs/editor/common/viewEvents.js';
import { ViewLineRenderingData } from '../../upstream/src/vs/editor/common/viewModel.js';
import { MonospaceLineBreaksComputerFactory } from '../../upstream/src/vs/editor/common/viewModel/monospaceLineBreaksComputer.js';
import { ViewModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelImpl.js';
import * as outgoing from '../../upstream/src/vs/editor/common/viewModelEventDispatcher.js';
import { ColorScheme } from '../../upstream/src/vs/platform/theme/common/theme.js';
import { IColorTheme, IThemeService } from '../../upstream/src/vs/platform/theme/common/themeService.js';
import { changedOptions } from './cursorConfiguration.js';
import { computeOptions, createConfigurations, createModel } from './cursorSetup.js';
import './cutCursors.js';
import { describeViewLine } from './lineProjection.js';
import { deleteLines, recompute, useWidthOfSpaces } from './linesLayout.js';
import { useRuleOfLastLine } from './guideRules.js';
import { asIfOthersWereHidden, sortByIds, withoutHidingAll } from './viewModelLines.js';
import { tokenizer } from './viewDecorations.js';

// VS Code takes a line for one of ASCII when the file has nothing else, also when
// a decoration adds another text to it. It then divides a long one anywhere, also
// inside an emoji. The port asks the text of the line, see port/notes/view.md.
const isBasicASCII = ViewLineRenderingData.isBasicASCII;
ViewLineRenderingData.isBasicASCII = line => isBasicASCII(line, true);

type Settings = Record<string, unknown>;

interface Step {
	kind: string;
	numbers: number[];
	text: string;
	settings: Settings;
	probes: number[];
}

interface Input {
	text: string;
	tabSize: number;
	settings: Settings;
	editors: number;
	steps: Step[];
}

const describeSelection = (selection: Selection) => [selection.selectionStartLineNumber, selection.selectionStartColumn, selection.positionLineNumber, selection.positionColumn];

export class Configuration {
	private readonly changed = new Emitter<ConfigurationChangedEvent>();
	readonly onDidChangeFast = this.changed.event;
	readonly onDidChange = this.changed.event;
	options: IComputedEditorOptions;
	private height = 100;
	private lineHeight = 19;

	constructor(private settings: Settings, private readonly log: (entry: unknown) => void) {
		this.options = this.compute();
	}

	private compute(): IComputedEditorOptions {
		return computeOptions(this.settings, { height: this.height, lineHeight: this.lineHeight });
	}

	update(settings: Settings, height: number, lineHeight: number): void {
		const before = this.options;
		this.settings = { ...this.settings, ...settings };
		this.height = height;
		this.lineHeight = lineHeight;
		this.options = this.compute();
		const event = changedOptions(before, this.options);
		if (event) {
			this.changed.fire(event);
		}
	}

	setModelLineCount(count: number): void {
		this.log(['lines', count]);
	}

	setViewLineCount(count: number): void {
		this.log(['viewLines', count]);
	}
}

export function viewModel(input: Input): unknown {
	const registration = TokenizationRegistry.register('plaintext', tokenizer);
	const model = createModel(input.text, createConfigurations({ brackets: [['{', '}'], ['(', ')']] }), { tabSize: input.tabSize });
	useRuleOfLastLine(model);
	const editor = new Editor(model, input);
	// An undo can fail next to half of a surrogate pair, see port/notes/model.md.
	const unexpectedErrorHandler = errorHandler.getUnexpectedErrorHandler();
	errorHandler.setUnexpectedErrorHandler(() => editor['log'].push(['unexpected']));
	try {
		return [editor.describe([0, 1, 2, 3, 4, 5]), ...input.steps.map(step => editor.perform(step))];
	} finally {
		editor.dispose();
		model.dispose();
		registration.dispose();
		errorHandler.setUnexpectedErrorHandler(unexpectedErrorHandler);
	}
}

class Editor extends ViewEventHandler {
	private log: unknown[] = [];
	private readonly store = new DisposableStore();
	private readonly configuration: Configuration;
	private readonly themeChanged = new Emitter<IColorTheme>();
	private readonly viewModel: ViewModel;
	private decorationIds: string[] = [];
	private readonly zones: string[] = [];

	constructor(private readonly model: TextModel, input: Input) {
		super();
		this.configuration = new Configuration(input.settings, entry => this.log.push(entry));
		const factory = new MonospaceLineBreaksComputerFactory(EditorOptions.wordWrapBreakBeforeCharacters.defaultValue, EditorOptions.wordWrapBreakAfterCharacters.defaultValue);
		const attached = Array.from({ length: input.editors }, () => model.onBeforeAttached());
		this.viewModel = withoutViewportStart(model, () => new ViewModel(
			1, this.configuration as unknown as IEditorConfiguration, model, factory, factory,
			() => { throw new Error('No animation'); },
			createConfigurations({ brackets: [['{', '}'], ['(', ')']] }),
			{ onDidColorThemeChange: this.themeChanged.event } as unknown as IThemeService,
			{ setVisibleLines: (lines, stabilized) => this.log.push(['visible', lines.map(({ startLineNumber, endLineNumber }) => [startLineNumber, endLineNumber]), stabilized]) },
			{ batchChanges: callback => callback() },
		));
		this.store.add({ dispose: () => attached.forEach(view => model.onBeforeDetached(view)) });
		correct(this.viewModel);
		this.viewModel.addViewEventHandler(this);
		this.store.add(this.viewModel.onEvent(event => this.log.push(describeOutgoingEvent(event))));
	}

	override dispose(): void {
		this.viewModel.dispose();
		this.store.dispose();
		super.dispose();
	}

	override handleEvents(events: view.ViewEvent[]): void {
		const described = events.map(describeViewEvent).map(event => [event, JSON.stringify(event)] as const);
		// A change of the options can say more than once that all decorations have changed.
		this.log.push(...described.filter(([, text], i) => text !== allDecorations || described[i - 1]?.[1] !== text).map(([event]) => event));
	}

	perform(step: Step): unknown {
		this.log = [];
		this.run(step);
		// The ids decide about the order of decorations with the same range when lines are hidden.
		return [this.decorationIds.map(id => id.split(';')[1]), this.log, this.describe(step.probes)];
	}

	private positionAt(number: number): Position {
		return this.model.getPositionAt(number % (this.model.getValueLength() + 1));
	}

	private viewLineAt(number: number): number {
		return 1 + number % this.viewModel.getLineCount();
	}

	/** The ranges between two of the numbers each. */
	private ranges(numbers: number[]): Range[] {
		return Array.from({ length: numbers.length >> 1 }, (_, i) => Range.fromPositions(this.positionAt(numbers[2 * i]), this.positionAt(numbers[2 * i + 1])));
	}

	private run({ kind, numbers, text, settings }: Step): unknown {
		const { model, viewModel } = this;
		const [first, second, third] = numbers;
		switch (kind) {
			case 'edit': {
				const offsets = numbers.map(number => number % (model.getValueLength() + 1)).sort((a, b) => a - b);
				const edits = Array.from({ length: offsets.length >> 1 }, (_, i) => i)
					.filter(i => i === 0 || offsets[2 * i] > offsets[2 * i - 1])
					.map(i => ({
						range: Range.fromPositions(model.getPositionAt(offsets[2 * i]), model.getPositionAt(first % 3 === 0 ? offsets[2 * i + 1] : offsets[2 * i])),
						text: i % 2 === 0 ? text : 'x',
					}));
				if (second % 2 === 0) {
					viewModel.executeEdits('test', edits, () => null, EditSources.unknown({ name: 'test' }));
				} else {
					model.pushEditOperations(null, edits, () => null);
				}
				return null;
			}
			case 'undo': return void model.undo();
			case 'type': return void viewModel.type(text, 'keyboard');
			case 'paste': return void viewModel.paste(text, first % 2 === 0, null, 'keyboard');
			case 'cut': return void viewModel.cut('keyboard');
			case 'hide':
				return void viewModel.setHiddenAreas(Array.from({ length: (numbers.length - 1) >> 1 }, (_, i) => {
					const from = 1 + numbers[2 * i + 1] % model.getLineCount();
					return new Range(from, 1, from + numbers[2 * i + 2] % 4, 1);
				}).sort(Range.compareRangesUsingStarts), sources[first % 3], true);
			case 'decorate':
				this.decorationIds = model.deltaDecorations(this.decorationIds, this.ranges(numbers).map((range, i) => ({
					range, options: createOptions(numbers[2 * i] ^ (numbers[2 * i + 1] << 3)),
				})), first % 3);
				return null;
			case 'configure':
				this.showOneSource();
				return void this.configuration.update(settings, 40 + first % 200, second % 4 === 0 ? 10 + third % 20 : 19);
			case 'tabSize':
				this.showOneSource();
				return void model.updateOptions({ tabSize: 1 + first % 4 });
			case 'scroll':
				viewModel.viewLayout.setScrollPosition({ scrollTop: first % (viewModel.viewLayout.getScrollHeight() + 1), scrollLeft: second % 50 }, ScrollType.Immediate);
				if (third % 3 > 0) {
					this.setViewport();
				}
				return null;
			case 'viewport': return void this.setViewport();
			case 'select':
				return void viewModel.setSelections('test', this.ranges(numbers).map(range => Selection.fromRange(range, first % 2 as 0 | 1)));
			case 'focus':
				viewModel.setHasFocus(first % 2 === 0);
				return void viewModel.setHasWidgetFocus(second % 2 === 0);
			case 'zones':
				return void viewModel.changeWhitespace(accessor => {
					const zone = this.zones[second % (this.zones.length + 1)];
					if (zone === undefined) {
						this.zones.push(accessor.insertWhitespace(first % (viewModel.getLineCount() + 1), second % 5, third % 60, first % 40));
					} else if (third % 2 === 0) {
						accessor.changeOneWhitespace(zone, first % (viewModel.getLineCount() + 1), third % 60);
					} else {
						accessor.removeWhitespace(zone);
						this.zones.splice(this.zones.indexOf(zone), 1);
					}
				});
			case 'value': return void model.setValue(text);
			case 'eol': return void model.pushEOL(first % 2 === 0 ? EndOfLineSequence.CRLF : EndOfLineSequence.LF);
			case 'theme': return void this.themeChanged.fire(theme);
			case 'composition': return void (first % 2 === 0 ? viewModel.onCompositionStart() : viewModel.onCompositionEnd());
			case 'stabilized': return void viewModel.visibleLinesStabilized();
			case 'reveal':
				switch (first % 6) {
					case 0: return void viewModel.revealAllCursors('test', second % 2 === 0, third % 2 === 0);
					case 1: return void viewModel.revealPrimaryCursor('test', second % 2 === 0, third % 2 === 0);
					case 2: return void viewModel.revealTopMostCursor('test');
					case 3: return void viewModel.revealBottomMostCursor('test');
					case 4: return void viewModel.restoreCursorState(this.ranges([second, third]).map(range => ({ inSelectionMode: !range.isEmpty(), selectionStart: range.getStartPosition(), position: range.getEndPosition() })));
					default: return void viewModel.revealRange('test', second % 2 === 0, new Range(1, 1, this.viewLineAt(third), 1), second % 5, third % 2);
				}
			case 'batch':
				return void viewModel.batchEvents(() => {
					viewModel.setSelections('test', this.ranges([first, second]).map(range => Selection.fromRange(range, 0)));
					viewModel.setHasFocus(third % 2 === 0);
					viewModel.type(text, 'keyboard');
				});
		}
		throw new Error(kind);
	}

	private setViewport(): void {
		const { viewModel } = this;
		const { startLineNumber, endLineNumber, centeredLineNumber } = viewModel.viewLayout.getLinesViewportData();
		viewModel.setViewport(startLineNumber, endLineNumber, centeredLineNumber);
	}

	/** The scenario of the lines says why both have to hide the same lines before all lines are made anew. */
	private showOneSource(): void {
		const areas = this.viewModel.getHiddenAreas();
		this.viewModel.setHiddenAreas([], sources[1], true);
		this.viewModel.setHiddenAreas([], sources[2], true);
		this.viewModel.setHiddenAreas(areas, sources[0], true);
	}

	describe(probes: number[]): unknown {
		const { model, viewModel } = this;
		const { viewLayout } = viewModel;
		const count = viewModel.getLineCount();
		const [from, to] = [this.viewLineAt(probes[0]), this.viewLineAt(probes[1])].sort((a, b) => a - b);
		const range = new Range(from, viewModel.getLineMinColumn(from), to, viewModel.getLineMaxColumn(to));
		const active = this.viewLineAt(probes[2]);
		const position = new Position(active, 1 + probes[3] % viewModel.getLineMaxColumn(active));
		const data = viewLayout.getLinesViewportData();
		const state = viewModel.saveState();
		const textRanges = this.ranges(probes);
		const offset = model.getOffsetAt(viewModel.coordinatesConverter.convertViewPositionToModelPosition(position));
		const copied = (emptySelectionClipboard: boolean, forceCRLF: boolean) => {
			const { sourceRanges, sourceText } = viewModel.getPlainTextToCopy([...textRanges, Range.fromPositions(textRanges[0].getStartPosition())], emptySelectionClipboard, forceCRLF);
			return sourceRanges.map((range, i) => [String(range), typeof sourceText === 'string' ? sourceText : sourceText[i]]);
		};
		return [
			Array.from({ length: count }, (_, i) => i + 1).map(line => [
				viewModel.getLineContent(line), viewModel.getLineLength(line), viewModel.getLineMinColumn(line), viewModel.getLineMaxColumn(line),
				viewModel.getLineFirstNonWhitespaceColumn(line), viewModel.getLineLastNonWhitespaceColumn(line),
				viewModel.getViewLineContinuesWithWrappedLine(line), viewModel.getLineIndentColumn(line), viewModel.getTextDirection(line),
				viewLayout.getVerticalOffsetForLineNumber(line), viewLayout.getLineHeightForLineNumber(line),
			]),
			[viewLayout.getScrollHeight(), viewLayout.getScrollWidth(), viewLayout.getCurrentScrollTop(), viewLayout.getCurrentScrollLeft()],
			[data.startLineNumber, data.endLineNumber, data.completelyVisibleStartLineNumber, data.completelyVisibleEndLineNumber],
			viewModel.getHiddenAreas().map(String),
			viewModel.getSelections().map(describeSelection),
			viewModel.getCursorStates().map(({ viewState }) => describeSelection(viewState.selection)),
			String(viewModel.getCompletelyVisibleViewRange()),
			String(viewModel.getCompletelyVisibleViewRangeAtScrollTop(probes[0] % 300)),
			viewModel.getVisibleRanges().map(String),
			viewModel.getVisibleRangesPlusViewportAboveBelow().map(String),
			String(viewModel.getViewRangeWithCursorPadding(range)),
			[state.scrollLeft, String(Position.lift(state.firstPosition)), state.firstPositionDeltaTop],
			Object.entries(viewModel.reduceRestoreState({ scrollLeft: 3, scrollTop: 0, firstPosition: this.positionAt(probes[4]), firstPositionDeltaTop: probes[5] % 9 })),
			[from, from + 1, to].filter(line => line <= to).map(line => describeRenderingData(viewModel.getViewportViewLineRenderingData(range, line))),
			describeRenderingData(viewModel.getViewLineRenderingData(active)),
			withoutTracked(viewModel.getDecorationsInViewport(range)).map(({ range, options }) => [String(range), options.description]),
			withoutTracked(viewModel.getMinimapDecorationsInRange(range)).map(({ range, options }) => [String(range), options.description]),
			viewModel.getAllOverviewRulerDecorations(new EditorTheme(theme)).map(({ color, zIndex, data }) => [color, zIndex, data]),
			viewModel.getFontSizeAtPosition(this.positionAt(probes[0])),
			[EndOfLinePreference.TextDefined, EndOfLinePreference.LF, EndOfLinePreference.CRLF].map(eol => [viewModel.getValueInRange(range, eol), viewModel.getValueLengthInRange(range, eol)]),
			offset + 1 > model.getValueLength() ? null : String(viewModel.modifyPosition(position, 1)),
			[-1, 1].map(sign => String(viewModel.deduceModelPositionRelativeToViewPosition(position, sign * (probes[4] % 7), probes[5] % 2))),
			[copied(true, true), copied(true, false), copied(false, false)],
			viewModel.cursorConfig.tabSize, viewModel.cursorConfig.readOnly,
		];
	}
}

/**
 * Without the ranges that the model tracks for the cursors and the viewport. They move without an event and show
 * nothing, and upstream keeps old ones when it has read the decorations of more lines than the view shows.
 */
function withoutTracked<T extends { options: IModelDecorationOptions }>(decorations: T[]): T[] {
	return decorations.filter(({ options }) => !options.description.startsWith('tracked-range'));
}

/**
 * Upstream tracks the start of the viewport before there is one, the port from the first one on. With as late a start
 * the decorations have the same ids on both sides.
 */
function withoutViewportStart(model: TextModel, create: () => ViewModel): ViewModel {
	const setTrackedRange = model._setTrackedRange;
	// Its range is the first one, before those of the cursors.
	model._setTrackedRange = () => {
		model._setTrackedRange = setTrackedRange;
		return '' as never;
	};
	try {
		return create();
	} finally {
		model._setTrackedRange = setTrackedRange;
	}
}

const sources = [undefined, 'a', 'b'];
const allDecorations = JSON.stringify(['decorations', true, true, true, true]);

const theme = { type: ColorScheme.DARK, getColor: () => undefined, defines: () => false } as unknown as IColorTheme;

/** Where port/notes/view_model.md says that upstream is wrong, it is made to do what the port does. */
export function correct(viewModel: ViewModel): void {
	const lines = viewModel['_lines'];
	const layout = viewModel.viewLayout['_linesLayout'];
	useWidthOfSpaces(viewModel.viewLayout);

	// It forgets that a line was wrapped anew when the next line of the same edit was not.
	let mappingChanged = false;
	const { onModelLineChanged } = lines;
	lines.onModelLineChanged = (...args) => {
		const [changed, ...events] = onModelLineChanged.apply(lines, args);
		mappingChanged ||= changed;
		return [mappingChanged, ...events];
	};
	const { onDidChangeContentOrInjectedText } = viewModel;
	viewModel.onDidChangeContentOrInjectedText = e => {
		mappingChanged = false;
		onDidChangeContentOrInjectedText.call(viewModel, e);
	};

	sortByIds(lines);

	// When all lines of the view are gone, it shows the first of the text again, but tells nobody.
	const { acceptVersionId } = lines;
	lines.acceptVersionId = version => {
		const isEmpty = lines.getViewLineCount() === 0;
		acceptVersionId.call(lines, version);
		if (isEmpty) {
			const count = lines.getViewLineCount();
			viewModel['_eventDispatcher'].beginEmitViewEvents().emitViewEvent(new view.ViewLinesInsertedEvent(1, count));
			viewModel['_eventDispatcher'].endEmitViewEvents();
			viewModel.viewLayout.onLinesInserted(1, count);
			// Not by the view layout, which would tell the height at once, before upstream has set those of the other lines.
			layout.changeLineHeights(accessor => {
				for (const { decorationId, startLineNumber, endLineNumber, lineHeight } of viewModel['_getCustomLineHeightsForLines'](1, 1)) {
					accessor.insertOrChangeCustomLineHeight(decorationId, startLineNumber, endLineNumber, lineHeight);
				}
			});
		}
	};

	// The areas can be the same, but not the lines that are hidden.
	const { setHiddenAreas } = lines;
	const captureViewport = viewModel['_captureStableViewport'];
	let viewport: ReturnType<typeof captureViewport>;
	viewModel['_captureStableViewport'] = () => viewport = captureViewport.call(viewModel);
	lines.setHiddenAreas = hidden => {
		const areas = withoutHidingAll(viewModel.model, hidden);
		if (setHiddenAreas.call(lines, areas)) {
			return true;
		}
		if (lines['_validModelVersionId'] !== viewModel.model.getVersionId()) {
			// Another view model has told of the edit first, and these lines have not seen it.
			return false;
		}
		const visible = new Set<number>();
		for (let line = 1; line <= lines.getViewLineCount(); line++) {
			visible.add(viewModel.coordinatesConverter.convertViewPositionToModelPosition(new Position(line, 1)).lineNumber);
		}
		const hiddenAreas = lines.getHiddenAreas();
		for (let line = 1; line <= viewModel.model.getLineCount(); line++) {
			if (visible.has(line) === hiddenAreas.some(area => area.startLineNumber <= line && line <= area.endLineNumber)) {
				asIfOthersWereHidden(viewModel.model as TextModel, () => setHiddenAreas.call(lines, areas));
				return true;
			}
		}
		// The view then stays where it is. Upstream goes back to the last lines that the view told it.
		(viewport as { viewportStartModelPosition: Position | null }).viewportStartModelPosition = null;
		return false;
	};

	// It asks the hidden areas, which an edit can have moved away from the lines that are hidden, and leaves out an
	// empty line at the end that follows hidden lines.
	viewModel['_toModelVisibleRanges'] = viewRange => {
		const { model, coordinatesConverter } = viewModel;
		const { startLineNumber, startColumn, endLineNumber, endColumn } = coordinatesConverter.convertViewRangeToModelRange(viewRange);
		const ranges: Range[] = [];
		for (let line = startLineNumber, from = line; line <= endLineNumber; line++) {
			if (!coordinatesConverter.modelPositionIsVisible(new Position(line, 1))) {
				from = line + 1;
			} else if (line === endLineNumber || !coordinatesConverter.modelPositionIsVisible(new Position(line + 1, 1))) {
				ranges.push(new Range(from, from === startLineNumber ? startColumn : 1, line, line === endLineNumber ? endColumn : model.getLineMaxColumn(line)));
			}
		}
		return ranges;
	};

	// The heights of the lines, as the scenario of LinesLayout explains.
	const { onLinesDeleted, changeLineHeights, setDefaultLineHeight } = layout;
	layout.onLinesDeleted = (from, to) => deleteLines({ ...bound(layout), onLinesDeleted: onLinesDeleted.bind(layout), changeLineHeights: changeLineHeights.bind(layout) } as typeof layout, from, to);
	layout.changeLineHeights = callback => {
		const result = changeLineHeights.call(layout, callback);
		recompute(layout);
		return result;
	};
	layout.setDefaultLineHeight = height => {
		setDefaultLineHeight.call(layout, height);
		recompute(layout);
	};
}

const bound = (layout: ViewModel['viewLayout']['_linesLayout']) => ({
	getCustomLineHeights: () => layout.getCustomLineHeights(),
	_lineHeightsManager: layout['_lineHeightsManager'],
});

function createOptions(flags: number): IModelDecorationOptions {
	const has = (bit: number) => (flags & bit) !== 0;
	return {
		description: String(flags),
		isWholeLine: has(1),
		inlineClassName: has(2) ? 'inline' : null,
		className: has(4) ? 'squiggly-error' : null,
		after: has(8) && has(16) ? { content: has(4096) ? 'after' : 'aftér' } : null,
		lineHeight: has(16) && has(32) ? (has(64) ? 1.5 : 2) : null,
		textDirection: has(64) ? (has(128) ? TextDirection.RTL : TextDirection.LTR) : null,
		overviewRuler: has(128) ? { color: has(256) ? '#ff0000' : '#00ff00', position: has(512) ? OverviewRulerLane.Left : OverviewRulerLane.Right } : null,
		zIndex: (flags >> 8) % 3,
		fontSize: has(512) && has(2) ? '20px' : null,
		fontWeight: has(512) && has(1024) ? 'bold' : null,
		showIfCollapsed: has(2048),
	};
}

function describeRenderingData(data: ViewLineRenderingData): unknown {
	return [
		describeViewLine({ ...data, inlineDecorations: [] } as unknown as Parameters<typeof describeViewLine>[0]),
		data.isBasicASCII, data.containsRTL, data.tabSize, data.textDirection, data.hasVariableFonts,
		data.inlineDecorations.map(({ range, inlineClassName, type }) => [String(range), inlineClassName, type]),
	];
}

const kinds = view.ViewEventType;

function describeViewEvent(event: view.ViewEvent): unknown {
	switch (event.type) {
		case kinds.ViewCompositionStart: return ['compositionStart'];
		case kinds.ViewCompositionEnd: return ['compositionEnd'];
		case kinds.ViewConfigurationChanged: return ['configuration', event.hasChanged(EditorOption.layoutInfo), event.hasChanged(EditorOption.readOnly)];
		case kinds.ViewCursorStateChanged: return ['cursors', event.selections.map(describeSelection), event.modelSelections.map(describeSelection), event.reason];
		case kinds.ViewDecorationsChanged: return ['decorations', event.affectsMinimap, event.affectsOverviewRuler, event.affectsGlyphMargin, event.affectsLineNumber];
		case kinds.ViewFlushed: return ['flushed'];
		case kinds.ViewFocusChanged: return ['focused', event.isFocused];
		case kinds.ViewLanguageConfigurationChanged: return ['languageConfiguration'];
		case kinds.ViewLineMappingChanged: return ['mapping'];
		case kinds.ViewLinesChanged: return ['changed', event.fromLineNumber, event.count];
		case kinds.ViewLinesDeleted: return ['deleted', event.fromLineNumber, event.toLineNumber];
		case kinds.ViewLinesInserted: return ['inserted', event.fromLineNumber, event.toLineNumber];
		case kinds.ViewRevealRangeRequest: return [
			'reveal', event.source, event.minimalReveal, event.range && String(event.range), event.selections && event.selections.map(describeSelection),
			event.verticalType, event.revealHorizontal, event.scrollType,
		];
		case kinds.ViewScrollChanged: return ['scrolled', event.scrollWidth, event.scrollLeft, event.scrollHeight, event.scrollTop];
		case kinds.ViewThemeChanged: return ['theme'];
		case kinds.ViewTokensChanged: return ['tokens', event.ranges.map(({ fromLineNumber, toLineNumber }) => [fromLineNumber, toLineNumber])];
		case kinds.ViewTokensColorsChanged: return ['tokensColors'];
		case kinds.ViewZonesChanged: return ['zones'];
	}
}

const { OutgoingViewModelEventKind: Kind } = outgoing;

function describeOutgoingEvent(event: outgoing.OutgoingViewModelEvent): unknown {
	switch (event.kind) {
		case Kind.ContentSizeChanged: return ['out size', event.contentWidth, event.contentHeight, event.contentWidthChanged, event.contentHeightChanged];
		case Kind.FocusChanged: return ['out focus', event.oldHasFocus, event.hasFocus];
		case Kind.WidgetFocusChanged: return ['out widgetFocus', event.oldHasFocus, event.hasFocus];
		case Kind.ScrollChanged: return ['out scroll', event.scrollWidth, event.scrollLeft, event.scrollHeight, event.scrollTop, event.scrollTopChanged];
		case Kind.ViewZonesChanged: return ['out zones'];
		case Kind.HiddenAreasChanged: return ['out hidden'];
		case Kind.ReadOnlyEditAttempt: return ['out readOnly'];
		case Kind.CursorStateChanged: return [
			'out cursors', event.oldSelections && event.oldSelections.map(describeSelection), event.selections.map(describeSelection),
			event.oldModelVersionId, event.modelVersionId, event.source, event.reason, event.reachedMaxCursorCount,
		];
		case Kind.ModelDecorationsChanged: return ['out decorations'];
		case Kind.ModelLanguageChanged: return ['out language'];
		case Kind.ModelLanguageConfigurationChanged: return ['out languageConfiguration'];
		case Kind.ModelContentChanged: return ['out content', event.event.versionId, event.event.changes.length];
		case Kind.ModelOptionsChanged: return ['out options', event.event.tabSize];
		case Kind.ModelTokensChanged: return ['out tokens', event.event.ranges.map(({ fromLineNumber, toLineNumber }) => [fromLineNumber, toLineNumber])];
		// Of one change; upstream has the ids of the decorations in another order.
		case Kind.ModelLineHeightChanged: return ['out heights', event.event.changes.map(({ ownerId, lineNumber, lineHeightMultiplier }) => [ownerId, lineNumber, lineHeightMultiplier])];
		case Kind.ModelFontChangedEvent: return ['out fonts', event.event.changes.map(({ ownerId, lineNumber }) => [ownerId, lineNumber])];
	}
}
