import './browserStandIns.js';
import { CoreEditorCommand, CoreEditingCommands, CoreNavigationCommands } from '../../upstream/src/vs/editor/browser/coreCommands.js';
import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { Disposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { ReplaceCommand } from '../../upstream/src/vs/editor/common/commands/replaceCommand.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorsController } from '../../upstream/src/vs/editor/common/cursor/cursor.js';
import { CursorConfiguration, EditOperationType, PartialCursorState } from '../../upstream/src/vs/editor/common/cursorCommon.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { ICommand, ICursorState, ScrollType } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { InputMode } from '../../upstream/src/vs/editor/common/inputMode.js';
import { TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { ILanguageConfigurationService } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { TextDirection } from '../../upstream/src/vs/editor/common/model.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { ModelInjectedTextChangedEvent } from '../../upstream/src/vs/editor/common/textModelEvents.js';
import { EditSources } from '../../upstream/src/vs/editor/common/textModelEditSource.js';
import { ViewCursorStateChangedEvent, ViewEvent, ViewRevealRangeRequestEvent, VerticalRevealType } from '../../upstream/src/vs/editor/common/viewEvents.js';
import { CursorStateChangedEvent, OutgoingViewModelEvent, ReadOnlyEditAttemptEvent, ViewModelEventsCollector } from '../../upstream/src/vs/editor/common/viewModelEventDispatcher.js';
import { describeSelection, describeState } from './cursors.js';
import { computeOptions, createModel, mergeOverlapping, WrappedView } from './cursorSetup.js';
import { typingLanguages } from './cursorTyping.js';
import './cutCursors.js';
import { createTwoLanguages, twoLanguageNames, twoLanguagesTokenizer } from './indentation.js';
import './undoWithoutChange.js';

interface Input {
	lines: string[];
	eol: string;
	languages: [number, number];
	tabSize: number;
	indentSize: number;
	insertSpaces: boolean;
	overtypes: boolean;
	options: Record<string, unknown>;
	width: number;
	indent: number;
	rests: boolean;
	steps: [string, ...any[]][];
}

const editingCommands = new Map<string, any>([
	CoreEditingCommands.LineBreakInsert, CoreEditingCommands.Outdent, CoreEditingCommands.Tab,
	CoreEditingCommands.DeleteLeft, CoreEditingCommands.DeleteRight,
].map(command => [command.id, command]));
const needsWritable = new Set(['lineBreakInsert', 'outdent', 'tab']);

const navigationCommands = new Map<string, any>(Object.values(CoreNavigationCommands)
	.filter(command => command instanceof CoreEditorCommand)
	.map(command => [(command as CoreEditorCommand<unknown>).id, command]));

/** The numbers of the kinds, without 1, which none has. */
const types = [0, 2, 3, 4, 5, 6];

/** As much of `viewModelImpl.ts` as the cursors need. */
class Editor {
	readonly model: TextModel;
	private readonly service: ILanguageConfigurationService;
	private readonly view: WrappedView;
	private readonly cursors: CursorsController;
	private readonly viewModel: any;
	private settings: Record<string, unknown>;
	private config: CursorConfiguration;
	private saved: ICursorState[];
	private width: number;
	/** What a listener of the text does at the next change. */
	private nested: (() => void) | undefined;
	private injected: string[] = [];
	private collector: ViewModelEventsCollector | null = null;
	private log: unknown[] = [];

	constructor(private readonly input: Input) {
		this.service = createTwoLanguages(input.languages.map(index => typingLanguages[index]));
		const { tabSize, indentSize, insertSpaces } = input;
		this.model = createModel(input.lines.join(input.eol), this.service, { tabSize, indentSize, insertSpaces, languages: twoLanguageNames });
		this.view = new WrappedView(this.model, input.width, input.indent);
		this.width = input.width;
		this.settings = input.options;
		this.config = this.createConfiguration();
		this.cursors = new CursorsController(this.model, this.view, this.view, this.config);
		this.cursors.setHasFocus(true);
		this.saved = this.cursors.saveState();
		this.viewModel = Object.assign(Object.create(this.view), {
			model: this.model,
			coordinatesConverter: this.view,
			getLineLength: (line: number) => this.view.getLineContent(line).length,
			getTextDirection: () => TextDirection.LTR,
			getHiddenAreas: () => [],
			getCompletelyVisibleViewRange: () => new Range(1, 1, this.view.getLineCount(), this.view.getLineMaxColumn(this.view.getLineCount())),
			getCursorStates: () => this.cursors.getCursorStates(),
			getPrimaryCursorState: () => this.cursors.getPrimaryCursorState(),
			getLastAddedCursorIndex: () => this.cursors.getLastAddedCursorIndex(),
			getCursorAutoClosedCharacters: () => this.cursors.getAutoClosedCharacters(),
			getPrevEditOperationType: () => this.cursors.getPrevEditOperationType(),
			setPrevEditOperationType: (type: EditOperationType) => this.cursors.setPrevEditOperationType(type),
			getCursorColumnSelectData: () => this.cursors.getCursorColumnSelectData(),
			setCursorColumnSelectData: (data: any) => this.cursors.setCursorColumnSelectData(data),
			setCursorStates: (source: string | undefined, reason: CursorChangeReason, states: PartialCursorState[] | null) =>
				this.collect(events => this.cursors.setStates(events, source, reason, states)),
			revealAllCursors: (source: string | undefined, horizontal: boolean, minimal = false) =>
				this.collect(events => this.cursors.revealAll(events, source, minimal, VerticalRevealType.Simple, horizontal, ScrollType.Smooth)),
			revealTopMostCursor: () => this.log.push(['top', String(this.cursors.getTopMostViewPosition())]),
			revealBottomMostCursor: () => this.log.push(['bottom', String(this.cursors.getBottomMostViewPosition())]),
		});
		// It changes with the options.
		Object.defineProperty(this.viewModel, 'cursorConfig', { get: () => this.config });
		this.model.registerViewModel({
			onDidChangeContentOrInjectedText: (event: any) => {
				if (event instanceof ModelInjectedTextChangedEvent) {
					// Unlike for a text, nobody tells the cursors that the lines are others.
					this.updateView();
					return;
				}
				this.updateView();
				this.collect(events => this.cursors.onLineMappingChanged(events));
			},
			emitContentChangeEvent: (event: any) => this.collect(events => this.cursors.onModelContentChanged(events, event)),
		} as any);
		this.model.onDidChangeContent(event => {
			this.log.push(['text', ...event.detailedReasons.map(reason => reason.toKey(3))]);
			const nested = this.nested;
			this.nested = undefined;
			nested?.();
		});
	}

	dispose(): void {
		this.cursors.dispose();
		this.model.dispose();
	}

	/** Injected text makes the lines of the view shorter. */
	private updateView(): void {
		this.view.width = this.model.getInjectedTextDecorations().length === 0 ? this.width : this.width % 12 + 1;
		this.view.update();
	}

	private createConfiguration(): CursorConfiguration {
		return new CursorConfiguration(twoLanguageNames[0], this.model.getOptions(), { options: computeOptions(this.settings) } as any, this.service);
	}

	private collect<T>(callback: (events: ViewModelEventsCollector) => T): T {
		if (this.collector) {
			return callback(this.collector);
		}
		const collector = this.collector = new ViewModelEventsCollector();
		try {
			return callback(collector);
		} finally {
			this.collector = null;
			this.log.push(...collector.viewEvents.map(describeViewEvent), ...collector.outgoingEvents.map(describeOutgoingEvent));
		}
	}

	private edit(callback: (events: ViewModelEventsCollector) => void): void {
		this.collect(this.config.readOnly ? events => events.emitOutgoingEvent(new ReadOnlyEditAttemptEvent()) : callback);
	}

	private pushUndoStop(): void {
		if (!this.config.readOnly) {
			this.model.pushStackElement();
		}
	}

	run(): unknown {
		const results: unknown[] = [];
		for (const step of this.input.steps) {
			this.log = [];
			if (this.input.rests) {
				this.model.tokenization.forceTokenization(this.model.getLineCount());
			}
			let failed = false;
			try {
				this.step(step);
			} catch {
				// Edits that overlap, as those of selections that do
				failed = true;
			}
			const data = this.cursors.getCursorColumnSelectData();
			results.push([
				failed, this.log, this.model.getValue(),
				this.cursors.getCursorStates().map(state => [describeState(state.modelState), describeState(state.viewState)]),
				this.cursors.getLastAddedCursorIndex(),
				types.indexOf(this.cursors.getPrevEditOperationType()),
				this.cursors.getAutoClosedCharacters().map(String),
				[data.isReal, data.fromViewLineNumber, data.fromViewVisualColumn, data.toViewLineNumber, data.toViewVisualColumn],
			]);
		}
		return results;
	}

	private selectionsAt(offsets: number[]): Selection[] {
		const length = this.model.getValueLength();
		const at = (i: number) => this.model.validatePosition(this.model.getPositionAt(offsets[i] % (length + 1)));
		const result: Selection[] = [];
		for (let i = 0; i < offsets.length; i += 2) {
			result.push(Selection.fromPositions(at(i), offsets[i + 1] % 3 > 0 ? at(i) : at(i + 1)));
		}
		return result;
	}

	private step([kind, ...args]: [string, ...any[]]): void {
		const { cursors, model } = this;
		switch (kind) {
			case 'type':
				for (const text of args[1]) {
					this.edit(events => cursors.type(events, text, args[0]));
				}
				break;
			case 'paste': this.edit(events => cursors.paste(events, args[0], args[1], args[2], 'keyboard', args[3])); break;
			case 'cut':
				// Also when the option is on again: only the next change of the cursors merges them.
				if (this.settings.multiCursorMergeOverlapping === false || mergeOverlapping(cursors.getSelections()).length < cursors.getSelections().length) {
					this.collect(events => cursors.setSelections(events, 'api', mergeOverlapping(cursors.getSelections()), CursorChangeReason.Explicit));
				}
				// A selection that ran backward begins one character earlier now when half of a surrogate pair is before it.
				if (mergeOverlapping(cursors.getSelections()).length < cursors.getSelections().length) {
					this.collect(events => cursors.setSelections(events, 'api', mergeOverlapping(cursors.getSelections()), CursorChangeReason.Explicit));
				}
				this.edit(events => cursors.cut(events, 'keyboard'));
				break;
			case 'compose': this.compose(args[0], args[1], args[2]); break;
			case 'replace': this.edit(events => cursors.compositionType(events, args[0], args[1], args[2], args[3], 'keyboard')); break;
			case 'move': this.collect(events => cursors.setSelections(events, 'api', this.selectionsAt(args[0]), CursorChangeReason.Explicit)); break;
			case 'command': {
				const id: string = args[0];
				if (editingCommands.has(id)) {
					if (!needsWritable.has(id) || !this.config.readOnly) {
						editingCommands.get(id).runCoreEditingCommand({
							pushUndoStop: () => this.pushUndoStop(),
							executeCommands: (source: string, commands: ICommand[]) => this.edit(events => cursors.executeCommands(events, commands, source)),
						}, this.viewModel, {});
					}
				} else if (id === 'undo' || id === 'redo') {
					if (!this.config.readOnly) {
						model[id]();
					}
				} else {
					navigationCommands.get(id).runCoreEditorCommand(this.viewModel, {});
				}
				break;
			}
			case 'commands': {
				const commands = cursors.getSelections().map((selection, i) => args[1] && i % 2 === 1 ? null : new ReplaceCommand(selection, args[0]));
				this.edit(events => cursors.executeCommands(events, commands as ICommand[], 'api'));
				break;
			}
			case 'first': {
				const command = new ReplaceCommand(cursors.getSelections()[0], args[0]);
				this.edit(events => cursors.executeCommand(events, command, 'api'));
				break;
			}
			case 'edits': {
				const [source, text, computes] = args;
				this.executeEdits(source, cursors.getSelections(), text, computes);
				break;
			}
			case 'ranges': this.executeEdits(args[0], this.selectionsAt(args[1]), args[2], args[3]); break;
			case 'nested': this.nested = () => this.runNested(args[0], args[1]); break;
			case 'start': this.edit(events => cursors.startComposition(events)); break;
			case 'end': this.edit(events => cursors.endComposition(events, args[0])); break;
			case 'outside': {
				const range = Range.lift(this.selectionsAt([args[0], args[1]])[0]);
				if (args[3]) {
					model.pushEditOperations(null, [{ range, text: args[2] }], () => null);
				} else {
					model.applyEdits([{ range, text: args[2] }]);
				}
				break;
			}
			case 'setValue': model.setValue(args[0]); break;
			case 'focus': cursors.setHasFocus(args[0]); break;
			case 'save': this.saved = cursors.saveState(); break;
			case 'restore': this.collect(events => cursors.restoreState(events, this.saved)); break;
			case 'options':
				this.settings = { ...this.settings, ...args[0] };
				this.config = this.createConfiguration();
				cursors.updateConfiguration(this.config);
				break;
			case 'wrap':
				this.width = args[0];
				this.updateView();
				this.collect(events => cursors.onLineMappingChanged(events));
				break;
			case 'inject': {
				const position = this.selectionsAt([args[0], 1])[0].getPosition();
				this.injected = model.deltaDecorations(this.injected, this.injected.length > 0 ? [] : [
					{ range: Range.fromPositions(position), options: { description: 'injected', showIfCollapsed: true, after: { content: 'text' } } },
				]);
				break;
			}
			case 'reveal':
				this.collect(events => cursors[args[4] ? 'revealAll' : 'revealPrimary'](events, 'api', args[0], args[1], args[2], args[3]));
				break;
			default: throw new Error(kind);
		}
	}

	private executeEdits(source: string, ranges: Range[], text: string | null, computes: boolean): void {
		this.edit(events => this.cursors.executeEdits(events, source, ranges.map(range => ({ range, text })), undo => computes
			? undo.map(edit => Selection.fromPositions(edit.range.getEndPosition()))
			: null, EditSources.unknown({ name: source })));
	}

	private runNested(kind: string, text: string): void {
		const { cursors, model } = this;
		const start = new Range(1, 1, 1, 1);
		switch (kind) {
			case 'type': this.edit(events => cursors.type(events, text, 'keyboard')); break;
			case 'edits': this.executeEdits('nested', [start], text, true); break;
			case 'outside': model.applyEdits([{ range: start, text }]); break;
			case 'move': this.collect(events => cursors.setSelections(events, 'api', [new Selection(1, 1, 1, 1)], CursorChangeReason.Explicit)); break;
			case 'undo':
				// With more than one, `CommandExecutor` has not yet left out the cursors of the commands that lose, and a later
				// redo brings them back.
				if (cursors.getSelections().length === 1) {
					model.undo();
				}
				break;
			default: throw new Error(kind);
		}
	}

	private compose(texts: string[], moves: number, source: string): void {
		const { cursors } = this;
		this.edit(events => cursors.startComposition(events));
		this.edit(events => cursors.type(events, texts[0], 'keyboard'));
		for (let i = 1; i < texts.length; i++) {
			this.edit(events => cursors.compositionType(events, texts[i], texts[i - 1].length, 0, 0, 'keyboard'));
		}
		if (moves < 2) {
			// Only the cursor moves, or a character behind it goes as well.
			this.edit(events => cursors.compositionType(events, '', 0, moves, -1, 'keyboard'));
		}
		this.edit(events => cursors.endComposition(events, source));
	}
}

function describeViewEvent(event: ViewEvent): unknown {
	if (event instanceof ViewCursorStateChangedEvent) {
		return ['cursors', event.selections.map(describeSelection), event.modelSelections.map(describeSelection), event.reason];
	}
	if (event instanceof ViewRevealRangeRequestEvent) {
		return [
			'reveal', event.source ?? 'keyboard', event.minimalReveal, event.range && String(event.range), event.selections && event.selections.map(describeSelection),
			event.verticalType, event.revealHorizontal, event.scrollType,
		];
	}
	throw new Error(`${event}`);
}

function describeOutgoingEvent(event: OutgoingViewModelEvent): unknown {
	if (event instanceof CursorStateChangedEvent) {
		return [
			'changed', event.oldSelections && event.oldSelections.map(describeSelection), event.selections.map(describeSelection),
			event.oldModelVersionId, event.modelVersionId, event.source, event.reason, event.reachedMaxCursorCount,
		];
	}
	return event instanceof ReadOnlyEditAttemptEvent ? ['readOnly'] : null;
}

export function cursorController(input: Input): unknown {
	const registration = TokenizationRegistry.register(twoLanguageNames[0], twoLanguagesTokenizer) ?? Disposable.None;
	const unexpectedErrorHandler = errorHandler.getUnexpectedErrorHandler();
	errorHandler.setUnexpectedErrorHandler(() => { });
	InputMode.setInputMode(input.overtypes ? 'overtype' : 'insert');
	const editor = new Editor(input);
	try {
		return editor.run();
	} finally {
		editor.dispose();
		InputMode.setInputMode('insert');
		errorHandler.setUnexpectedErrorHandler(unexpectedErrorHandler);
		registration.dispose();
	}
}
