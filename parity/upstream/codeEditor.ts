import './browserStandIns.js';
import { CoreNavigationCommands } from '../../upstream/src/vs/editor/browser/coreCommands.js';
import { StableEditorScrollState } from '../../upstream/src/vs/editor/browser/stableEditorScroll.js';
import { IdentityCoordinatesConverter } from '../../upstream/src/vs/editor/common/coordinatesConverter.js';
import { CursorUndoRedoController } from '../../upstream/src/vs/editor/contrib/cursorUndo/browser/cursorUndo.js';
import { SelectionAnchorController } from '../../upstream/src/vs/editor/contrib/anchorSelect/browser/anchorSelect.js';
import { EditorAction, EditorExtensionsRegistry } from '../../upstream/src/vs/editor/browser/editorExtensions.js';
import { CursorContext } from '../../upstream/src/vs/editor/common/cursor/cursorContext.js';
import { DeleteOperations } from '../../upstream/src/vs/editor/common/cursor/cursorDeleteOperations.js';
import { TypeOperations } from '../../upstream/src/vs/editor/common/cursor/cursorTypeOperations.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { ILanguageService } from '../../upstream/src/vs/editor/common/languages/language.js';
import { ITextModel } from '../../upstream/src/vs/editor/common/model.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { ICodeEditorViewState, ScrollType } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { INotificationService } from '../../upstream/src/vs/platform/notification/common/notification.js';
import { ServiceCollection } from '../../upstream/src/vs/platform/instantiation/common/serviceCollection.js';
import { TestNotificationService } from '../../upstream/src/vs/platform/notification/test/common/testNotificationService.js';
import { errorHandler, setUnexpectedErrorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { createCodeEditorServices, instantiateTestCodeEditor, TestCodeEditor } from '../../upstream/src/vs/editor/test/browser/testCodeEditor.js';
import { instantiateTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';
import { describeSelection } from './cursors.js';
import './cutCursors.js';
import { followBeforeTelling, holdWhileFollowing } from './editsWithinEdits.js';
import { endQuietly, ignoreIfDisposed } from './textModel.js';
import { correct } from './viewModel.js';

type Step = [string, ...any[]];

interface Input {
	texts: string[];
	settings: Record<string, unknown>;
	/** What the first of two listeners does the first time that it hears of an event. */
	reactions: Record<string, Step>;
	steps: Step[];
}

/** For which selections upstream has made the commands of a result. */
const madeFor = new WeakMap<object, Selection[]>();

/** Keeps in `madeFor` what the function `name` gets in its argument `index`. */
function rememberSelections(operations: any, name: string, index: number): void {
	const make = operations[name];
	operations[name] = function (...args: any[]) {
		const selections = [...args[index]]; // `cut` sorts its own.
		const result = make.apply(this, args);
		if (result) {
			madeFor.set(result, selections);
		}
		return result;
	};
}
rememberSelections(TypeOperations, 'typeWithInterceptors', 4);
rememberSelections(TypeOperations, 'typeWithoutInterceptors', 3);
rememberSelections(TypeOperations, 'compositionType', 3);
rememberSelections(TypeOperations, 'compositionEndWithInterceptors', 4);
rememberSelections(TypeOperations, 'paste', 2);
rememberSelections(DeleteOperations, 'cut', 2);

/**
 * The rules of the port for a listener that uses the editor in the middle of an edit:
 * - After `executeEdits` the edit around it is still one of the editor itself. Upstream takes the rest of it for that of
 *   somebody else, looks for cursors that are not tracked, and reports a `TypeError`.
 * - When the cursors are not in the text any more, nothing is known of what a composition has typed.
 * - The commands of a key belong to the cursors that they were made for. To make them can compute the brackets of the
 *   text, and who hears of that can change the cursors. Upstream runs them with the new ones: it then has a cursor of each
 *   kind, or reports a `TypeError` when there are fewer.
 */
function editWithin(cursor: any): void {
	const { executeEdits, setSelections, startComposition, endComposition, _executeEditOperation, _model: model } = cursor;
	cursor._executeEditOperation = (result: any, reason: unknown) => {
		const selections = result && madeFor.get(result);
		if (selections) {
			// Upstream asks once, just before it runs the commands.
			const cursors = cursor._cursors;
			cursors.getSelections = () => {
				delete cursors.getSelections;
				return selections;
			};
		}
		try {
			_executeEditOperation.call(cursor, result, reason);
		} finally {
			delete cursor._cursors.getSelections; // It does not ask when the text is gone.
		}
	};
	cursor.executeEdits = (...args: unknown[]) => {
		const wasHandling = cursor._isHandling;
		const [events, source, edits, computeSelections, ...rest] = args as [unknown, unknown, unknown, (undoEdits: unknown) => unknown, ...unknown[]];
		let computed: unknown;
		cursor.setSelections = (...selections: unknown[]) => {
			// A listener can select something before the edit does, also in the middle of an edit of its own.
			if (computed && selections[2] === computed) {
				cursor._isHandling = wasHandling;
			}
			setSelections.apply(cursor, selections);
		};
		try {
			executeEdits.call(cursor, events, source, edits, (undoEdits: unknown) => computed = computeSelections(undoEdits), ...rest);
		} finally {
			cursor._isHandling = wasHandling;
			cursor.setSelections = setSelections;
		}
	};
	const isBehind = () => cursor.getSelections().some((selection: Selection) =>
		selection.endLineNumber > model.getLineCount() || selection.endColumn > model.getLineMaxColumn(selection.endLineNumber));
	cursor.startComposition = (...args: unknown[]) => {
		if (isBehind()) {
			cursor._compositionState = null;
		} else {
			startComposition.apply(cursor, args);
		}
	};
	cursor.endComposition = (...args: unknown[]) => {
		if (isBehind()) {
			cursor._compositionState = null;
		}
		endComposition.apply(cursor, args);
	};
}

interface Editor {
	run(step: Step): unknown;
	loseFocus(text: ITextModel): void;
	showAllLines(): void;
	hidesLines(): boolean;
	describe(): unknown;
}

/** The commands that keep something for each editor. */
const placeActions = new Map([...EditorExtensionsRegistry.getEditorActions()].map(action => [action.id, action as EditorAction]));

/** There is nothing left to do in `setModel`. */
class Settled { }

const options = [
	EditorOption.readOnly, EditorOption.layoutInfo, EditorOption.wordWrap, EditorOption.fontInfo, EditorOption.multiCursorLimit, EditorOption.scrollBeyondLastLine,
];

export function codeEditor(input: Input): unknown {
	const store = new DisposableStore();
	const log: unknown[] = [];
	// When a listener disposes of the text during an edit, upstream reports an error and the port none.
	const onError = errorHandler.getUnexpectedErrorHandler();
	setUnexpectedErrorHandler(error => {
		if (error.message !== 'Model is disposed!') {
			log.push(['error']);
		}
	});
	const notifications = new class extends TestNotificationService {
		override prompt(severity: any, message: any, choices: any): any {
			log.push(['prompt', message.toString()]);
			return super.prompt(severity, message, choices);
		}
	};
	const services = createCodeEditorServices(store, new ServiceCollection([INotificationService, notifications]));
	store.add(services.get(ILanguageService).registerLanguage({ id: 'other' }));
	const texts = input.texts.map(text => store.add(instantiateTextModel(services, text, null, {
		// Otherwise the brackets are looked for when `run` below asks for the decorations.
		bracketColorizationOptions: { enabled: false, independentColorPoolPerBracketType: false },
	})));
	for (const text of texts) {
		endQuietly(text);
		followBeforeTelling(text);
	}
	const indexOf = (text: ITextModel | null) => text && texts.indexOf(text as any);
	const reactions = { ...input.reactions };
	const editors: Editor[] = [];
	const react = (name: string, step: (step: Step) => void) => {
		const reaction = reactions[name];
		if (reaction) {
			delete reactions[name];
			step(reaction);
		}
	};
	// Whoever listens to the text itself hears of an edit in the middle of it.
	for (const text of texts) {
		store.add(text.onDidChangeContent(e => {
			log.push(['raw', indexOf(text), e.versionId]);
			react('raw', editors[0].run);
		}));
	}
	for (let i = 0; i < 2; i++) {
		editors.push(createEditor(i));
	}
	try {
		return input.steps.map(describe);
	} finally {
		store.dispose();
		setUnexpectedErrorHandler(onError);
	}

	function describe(step: Step): unknown {
		log.length = 0;
		const result = editors[0].run(step) ?? null;
		return [result, log.slice(), ...editors.map(editor => editor.describe()), texts.map(text => text.isDisposed() ? null : [
			text.getValue(), text.getAttachedEditorCount(),
			text.getAllDecorations().filter(decoration => ['test', 'selection-anchor'].includes(decoration.options.description)).map(decoration => String(decoration.range)),
		])];
	}

	function createEditor(number: number): Editor {
		const editor = store.add(instantiateTestCodeEditor(services, null, { ...input.settings, hasTextFocus: false })) as unknown as TestCodeEditor;
		editor.registerAndInstantiateContribution(CursorUndoRedoController.ID, CursorUndoRedoController);
		const anchors = editor.registerAndInstantiateContribution(SelectionAnchorController.ID, SelectionAnchorController);
		// Upstream sets its key after the listeners have heard of the anchor. A command of theirs
		// does not find the first one, but the next one, as the key is set from before. And one
		// that is set while another is cancelled has no key.
		let anchorId: string | undefined;
		let anchorText: unknown;
		Object.defineProperty(anchors, 'decorationId', {
			get: () => anchorId,
			set: (id: string | undefined) => {
				anchorId = id;
				anchorText = editor.getModel();
			},
		});
		const isAnchorSet = () => !!anchorId && anchorText === editor.getModel();
		// The view would give the focus to the new view model.
		editor.focus = () => editor.getViewModel()?.setHasFocus(true);
		editor['_createView'] = viewModel => {
			correct(viewModel);
			editWithin(viewModel['_cursor']);
			// The same when it is disposed of by who hears of the size of the text, before the change is worked through.
			const { model, onDidChangeContentOrInjectedText } = viewModel;
			viewModel.onDidChangeContentOrInjectedText = e => ignoreIfDisposed(model, () => onDidChangeContentOrInjectedText.call(viewModel, e));
			holdWhileFollowing(viewModel);
			const { emitFollowedChanges } = viewModel as any;
			(viewModel as any).emitFollowedChanges = () => ignoreIfDisposed(model, emitFollowedChanges);
			// Or by who hears of the decorations of the hidden lines.
			const { setHiddenAreas } = viewModel;
			viewModel.setHiddenAreas = (...args) => ignoreIfDisposed(model, () => setHiddenAreas.apply(viewModel, args));
			// The port leaves no decorations of them in a text that the editor has let go of meanwhile.
			const lines = viewModel['_lines'] as any;
			const { setHiddenAreas: setHiddenLines } = lines;
			lines.setHiddenAreas = (ranges: Range[]) => {
				const hasChanged = setHiddenLines.call(lines, ranges);
				if (viewModel['_store'].isDisposed && !model.isDisposed()) {
					lines.hiddenAreasDecorationIds = model.deltaDecorations(lines.hiddenAreasDecorationIds, []);
				}
				return hasChanged;
			};
			// The rule of the port: a view model that the editor has let go of in the middle of an edit does not count the
			// lines for the editor any more. Upstream makes the line numbers as wide as the text needs that was left.
			const configuration = viewModel['_configuration'] as any;
			(viewModel as any)._configuration = Object.assign(Object.create(configuration), Object.fromEntries(
				['setModelLineCount', 'setViewLineCount'].map(name => [name, (count: number) => {
					if (!viewModel['_store'].isDisposed) {
						configuration[name](count);
					}
				}])));
			// Nor does it follow the text any more. Upstream asks it where the cursors are, so that an edit that goes on
			// ends with an error or in a wrong place; the rule of the port is to ask the text alone.
			const { dispose } = viewModel;
			viewModel.dispose = () => {
				dispose.call(viewModel);
				const cursor = viewModel['_cursor'];
				cursor.context = new CursorContext(model, model, new IdentityCoordinatesConverter(model), cursor.context.cursorConfig);
				cursor['_cursors'].updateContext(cursor.context);
			};
			// And for the cursors, when who hears of an edit or of its cursors does it.
			const { _withViewEventsCollector } = viewModel as any;
			viewModel['_withViewEventsCollector'] = callback => {
				let result: any;
				ignoreIfDisposed(model, () => result = _withViewEventsCollector.call(viewModel, callback));
				const cursor = viewModel['_cursor'] as any;
				if (editor.getViewModel() !== viewModel && !model.isDisposed()) {
					// The edit went on after a listener has shown another text. What upstream leaves in the old one goes here.
					cursor._autoClosedActions.splice(0).forEach((action: { dispose(): void }) => action.dispose());
				}
				return result;
			};
			return [null!, false];
		};
		// The rule of the port: nobody is told of a range in a text that is gone.
		editor['_paste'] = (source, text, pasteOnNewLine) => {
			const { viewModel } = editor['_modelData']!;
			const start = viewModel.getSelection().getStartPosition();
			viewModel.paste(text, pasteOnNewLine, null, source, false);
			if (editor.getViewModel() === viewModel) {
				editor['_onDidPaste'].fire({ range: Range.fromPositions(start, viewModel.getSelection().getStartPosition()), languageId: null });
			}
		};
		// When the listeners dispose of the text before it is typed, upstream throws a `TypeError`.
		editor['_type'] = (source, text) => {
			if (editor.hasModel() && text.length > 0) {
				editor['_onWillType'].fire(text);
				if (editor.hasModel()) {
					editor.getViewModel()!.type(text, source);
					editor['_onDidType'].fire(text);
				}
			}
		};
		// The rule of the port: who heard that a composition begins hears that it ends, when another text comes, and then no
		// second time.
		let isComposing = false;
		let hasEnded = false;
		const { _startComposition, _endComposition, setModel } = editor as any;
		editor['_startComposition'] = () => {
			isComposing = true;
			_startComposition.call(editor);
		};
		editor['_endComposition'] = source => {
			if (isComposing) {
				isComposing = false;
				_endComposition.call(editor, source);
			}
		};
		const _onWillChangeModel = editor['_onWillChangeModel'] as any;
		const { fire } = _onWillChangeModel;
		const shown = () => editor.getModel()?.uri ?? null;
		const isGone = (uri: unknown) => texts.some(text => text.isDisposed() && String(text.uri) === String(uri));
		// The rule of the port: when a listener shows yet another text before, or disposes of the one that is shown, the next
		// event names what is shown now. Nothing happens if that is the wanted one already. When it disposes of the wanted
		// one, the editor has no text then; upstream lets go of the old one and throws.
		_onWillChangeModel.fire = (e: { oldModelUrl: unknown; newModelUrl: unknown }) => {
			fire.call(_onWillChangeModel, e);
			if (isGone(e.newModelUrl)) {
				e.newModelUrl = null;
			}
			if (hasEnded || String(shown()) === String(e.newModelUrl)) {
				throw new Settled();
			}
			e.oldModelUrl = shown();
		};
		editor.setModel = model => {
			if (model !== editor.getModel()) {
				editor['_endComposition']('keyboard');
			}
			// Who hears of that end can dispose of the new one too.
			if (model?.isDisposed()) {
				model = null;
				isLost = true;
			}
			try {
				if (!hasEnded) {
					setModel.call(editor, model);
				}
			} catch (error) {
				if (!(error instanceof Settled)) {
					throw error;
				}
			} finally {
				isLost = false;
			}
		};
		// The rule of the port: the focus stays when the text goes. The steps take it away before, but not when a listener
		// disposes of the text that comes: then `setModel` takes it next.
		let staysFocused = false;
		let isLost = false;
		const textFocus = editor['_editorTextFocus'];
		const { setValue } = textFocus;
		textFocus.setValue = hasFocus => {
			if (staysFocused) {
				staysFocused = false;
			} else {
				setValue.call(textFocus, hasFocus);
			}
		};
		// The rule of the port: what another text changes in the options is told after that text.
		const held: unknown[][] = [];
		let isAttaching = false;
		// Where the cursor was when a whole line was pasted.
		let lineAt: Position | undefined;
		const { _attachModel, _postDetachModelCleanup, _onDidChangeConfiguration, _onDidPaste } = editor as any;
		// A line that is pasted above that of the cursor does not begin at the column of the cursor. It is
		// said when the event begins, because a listener can paste too before the next one hears of it.
		const tellPaste = _onDidPaste.fire;
		_onDidPaste.fire = (e: { range: Range }) => tellPaste.call(_onDidPaste, lineAt?.equals(e.range.getStartPosition()) && e.range.endLineNumber > lineAt.lineNumber ? { ...e, range: new Range(e.range.startLineNumber, 1, e.range.endLineNumber, 1) } : e);
		const tellOptions = _onDidChangeConfiguration.fire;
		_onDidChangeConfiguration.fire = (e: unknown) => isAttaching ? held.at(-1)!.push(e) : tellOptions.call(_onDidChangeConfiguration, e);
		editor['_attachModel'] = model => {
			held.push([]);
			isAttaching = true;
			staysFocused = isLost || !!model?.isDisposed() || !model && editor.hasTextFocus();
			isLost = false;
			try {
				_attachModel.call(editor, staysFocused ? null : model);
			} finally {
				isAttaching = false;
			}
			// The rule of the port: everybody hears whether the focus is there. The event of the old text can wait behind
			// another one, whose listener shows the new text or disposes of the old one. Upstream forgets it then.
			setValue.call(textFocus, editor.hasTextFocus());
		};
		editor['_postDetachModelCleanup'] = model => {
			_postDetachModelCleanup.call(editor, model);
			if (!hasEnded) {
				held.pop()?.forEach(e => tellOptions.call(_onDidChangeConfiguration, e));
			}
		};
		const states = new Map<string, ICodeEditorViewState | null>();
		let decorations: string[] = [];
		let spaces: { owner: unknown; ids: string[] } | undefined;

		const run = ([name, ...args]: Step): unknown => {
			if (name === 'other') {
				return editors[1 - number].run(args as unknown as Step);
			}
			if (hasEnded) {
				return 'ended';
			}
			if (name === 'end') {
				hasEnded = true;
				editor.dispose();
				return;
			}
			if (name === 'options' || name === 'tabSize') {
				// An edit can move a region away from its hidden lines. Upstream hides those of the region when the lines are
				// wrapped anew, the port keeps them as they are; the scenario viewModel has that.
				// Another editor can show the same text, whose tabs change. Who hears that all lines are shown can hide some
				// again, and edit the text then.
				const shown = name === 'tabSize' ? editors : [editors[number]];
				do {
					shown.forEach(editor => editor.showAllLines());
				} while (shown.some(editor => editor.hidesLines()));
			}
			const model = editor.getModel();
			switch (name) {
				case 'text': {
					const text = args[0] === null ? null : texts[args[0]];
					if (text?.isDisposed()) {
						return 'gone';
					}
					if (!text && editor.hasTextFocus()) {
						run(['focus', false]);
					}
					editor.setModel(text);
					return;
				}
				case 'options':
					editor.updateOptions(args[0]);
					return;
			}
			if (!model) {
				return 'none';
			}
			switch (name) {
				case 'dispose': {
					for (const other of editors) {
						other.loseFocus(model);
					}
					model.dispose();
					return;
				}
				case 'type':
					editor.trigger('keyboard', 'type', { text: args[0] });
					return;
				case 'paste': {
					// A listener can paste in the middle of a paste.
					const outer = lineAt;
					const isLine = args[1] && editor.getSelections()?.length === 1 && editor.getSelection()!.isEmpty() && /^[^\n]*\n$/.test(args[0]);
					lineAt = isLine ? editor.getPosition()! : undefined;
					try {
						editor.trigger('keyboard', 'paste', { text: args[0], pasteOnNewLine: args[1], multicursorText: null, mode: null });
					} finally {
						lineAt = outer;
					}
					return;
				}
				case 'cut':
					editor.trigger('keyboard', 'cut', undefined);
					return;
				case 'compose':
					editor.trigger('keyboard', 'compositionStart', undefined);
					editor.trigger('keyboard', 'compositionType', { text: args[0], replacePrevCharCnt: args[1], replaceNextCharCnt: 0, positionDelta: 0 });
					editor.trigger('keyboard', 'compositionEnd', undefined);
					return;
				case 'select':
					editor.setSelections((args[0] as [number, number, number, number][]).map(selection => new Selection(...selection)), 'test');
					return;
				case 'edit':
					return editor.executeEdits('test', [{ range: new Range(...args[0] as [number, number, number, number]), text: args[1] }],
						args[2] ? [new Selection(...args[2] as [number, number, number, number])] : undefined);
				case 'stop':
					editor.pushUndoStop();
					return;
				case 'unstop':
					editor.popUndoStop();
					return;
				case 'undo':
					model.undo();
					return;
				case 'redo':
					model.redo();
					return;
				case 'language':
					model.setLanguage(args[0]);
					return;
				case 'tabSize':
					model.updateOptions({ tabSize: args[0] });
					return;
				case 'width':
					editor.getViewModel()!.viewLayout.setMaxLineWidth(args[0]);
					return;
				case 'scroll':
					editor.setScrollPosition({ scrollTop: args[0], scrollLeft: args[1] });
					return;
				case 'place': {
					const anchor = () => {
						const id = anchors['decorationId'];
						return id && isAnchorSet() ? editor.getModel()?.getDecorationRange(id)?.getStartPosition() : undefined;
					};
					const needsAnchor = /Anchor/.test(args[0]) && args[0] !== 'editor.action.setSelectionAnchor';
					const canRun = !needsAnchor || !!anchor();
					if (canRun) {
						placeActions.get(args[0])!.run(null!, editor, {});
					}
					return [canRun, anchor()?.toString() ?? null];
				}
				case 'reveal':
					editor.revealRange(new Range(...args[0] as [number, number, number, number]), 1);
					return;
				case 'focus':
					editor.setHasTextFocus(args[0]);
					editor.getViewModel()!.setHasFocus(args[0]);
					return;
				case 'fold':
					editor.setHiddenAreas(args[0] ? [new Range(args[0], 1, args[1], 1)] : [], undefined, true);
					return;
				case 'decorate':
					editor.changeDecorations(accessor => decorations = accessor.deltaDecorations(decorations, args[0] ? [{ range: new Range(...args[0] as [number, number, number, number]), options: { description: 'test' } }] : []));
					return;
				case 'save':
					states.set(String(indexOf(model)), editor.saveViewState());
					return;
				case 'restore': {
					const state = states.get(String(indexOf(model)));
					if (state) {
						// `restoreViewState` does this with a view only.
						const viewModel = editor.getViewModel()!;
						viewModel.restoreCursorState(state.cursorState);
						viewModel.viewLayout.setScrollPosition(viewModel.reduceRestoreState(state.viewState), ScrollType.Immediate);
						viewModel.visibleLinesStabilized();
					}
					return;
				}
				case 'react':
					reactions[args[0]] = args[1];
					return;
				case 'draw': {
					const viewModel = editor.getViewModel();
					viewModel?.setViewport(viewModel.viewLayout.getLinesViewportData().startLineNumber, 0, 0);
					return;
				}
				case 'top':
					return [editor.getTopForPosition(args[0], args[1]), editor.getBottomForLineNumber(args[0])];
				case 'space': {
					const viewModel = editor.getViewModel()!;
					const before = spaces?.owner === viewModel ? spaces.ids : [];
					viewModel.viewLayout.changeWhitespace(accessor => {
						before.forEach(id => accessor.removeWhitespace(id));
						spaces = {
							owner: viewModel,
							ids: (args[0] as [number, number][]).map(([line, height]) => accessor.insertWhitespace(Math.min(line, viewModel.getLineCount()), 0, height, 0)),
						};
					});
					return;
				}
				case 'keep': {
					const scroll = StableEditorScrollState.capture(editor);
					if (args[0] === 'place') {
						// The rule of the port: also when the text is as high as before, as what is above can have moved below.
						(scroll as any)._initialContentHeight = NaN;
					}
					const results = (args.slice(1) as Step[]).map(step => run(step) ?? null);
					// The rule of the port: only in the same text.
					if (!hasEnded && editor.getModel() === model) {
						if (args[0] === 'place') {
							scroll.restore(editor);
						} else {
							scroll.restoreRelativeVerticalPositionOfCursor(editor);
						}
					}
					return results;
				}
				case 'move':
					CoreNavigationCommands.CursorDown.runEditorCommand(null!, editor, args[0]);
					return;
			}
			throw new Error(name);
		};

		const listen = (listener: number) => {
			listener += 2 * number;
			const on = <T>(name: string, event: (listener: (event: T) => void) => { dispose(): void }, describe: (event: T) => unknown = () => null) => store.add(event(e => {
				log.push([listener, name, describe(e), indexOf(editor.getModel()), editor.hasModel() ? describeSelection(editor.getSelection()!) : null]);
				if (listener === 0) {
					react(name, run);
				}
			}));
			const uris = (uri: { toString(): string } | null) => uri && texts.findIndex(text => String(text.uri) === String(uri));
			on('willText', editor.onWillChangeModel, e => [uris(e.oldModelUrl), uris(e.newModelUrl)]);
			on('text', editor.onDidChangeModel, e => [uris(e.oldModelUrl), uris(e.newModelUrl)]);
			on('content', editor.onDidChangeModelContent, e => [e.versionId, e.isUndoing, e.isRedoing, e.isFlush, e.changes.map(change => [String(change.range), change.rangeOffset, change.rangeLength, change.text])]);
			on('language', editor.onDidChangeModelLanguage, e => [e.oldLanguage, e.newLanguage, e.source]);
			on('textOptions', editor.onDidChangeModelOptions, e => [e.tabSize, e.indentSize, e.insertSpaces, e.trimAutoWhitespace]);
			on('decorations', editor.onDidChangeModelDecorations);
			on('options', editor.onDidChangeConfiguration, e => options.map(option => e.hasChanged(option)));
			on('cursor', editor.onDidChangeCursorSelection, e => [[e.selection, ...e.secondarySelections].map(describeSelection), e.oldSelections?.map(describeSelection) ?? null, e.modelVersionId, e.oldModelVersionId, e.source, e.reason]);
			on('scroll', editor.onDidScrollChange, e => [e.scrollTop, e.scrollLeft, e.scrollWidth, e.scrollHeight, e.scrollTopChanged, e.scrollLeftChanged, e.scrollWidthChanged, e.scrollHeightChanged]);
			on('contentSize', editor.onDidContentSizeChange, e => [e.contentWidth, e.contentHeight, e.contentWidthChanged, e.contentHeightChanged]);
			on('hidden', editor.onDidChangeHiddenAreas);
			on('readOnly', editor.onDidAttemptReadOnlyEdit);
			// The rule of the port: it only tells that the focus is lost if it was there.
			let hadFocus = false;
			on('focus', listener => editor.onDidFocusEditorText(() => listener(hadFocus = true)), hasFocus => hasFocus);
			on('focus', listener => editor.onDidBlurEditorText(() => hadFocus && listener(hadFocus = false)), hasFocus => hasFocus);
			on('willType', editor.onWillType, text => text);
			on('didType', editor.onDidType, text => text);
			on('paste', editor.onDidPaste, e => String(e.range));
			on('composition', editor.onDidCompositionStart, () => true);
			on('composition', editor.onDidCompositionEnd, () => false);
		};
		listen(0);
		listen(1);

		return {
			run,
			showAllLines: () => {
				if (!hasEnded) {
					editor.setHiddenAreas([], undefined, true);
				}
			},
			hidesLines: () => !hasEnded && !!editor.getViewModel()?.getHiddenAreas().length,
			loseFocus: text => {
				if (editor.getModel() === text && editor.hasTextFocus()) {
					run(['focus', false]);
				}
			},
			describe: () => [indexOf(editor.getModel()), editor.hasModel() ? [
				editor.getSelections()!.map(describeSelection), editor.getScrollTop(), editor.getScrollLeft(), editor.getVisibleRanges().map(String),
			] : null],
		};
	}
}
