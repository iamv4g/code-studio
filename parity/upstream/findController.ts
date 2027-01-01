import './browserStandIns.js';
import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { escapeRegExpCharacters } from '../../upstream/src/vs/base/common/strings.js';
import { EditorCommand, EditorAction, EditorExtensionsRegistry } from '../../upstream/src/vs/editor/browser/editorExtensions.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { EndOfLineSequence } from '../../upstream/src/vs/editor/common/model.js';
import { FindController } from '../../upstream/src/vs/editor/contrib/find/browser/findController.js';
import { CONTEXT_FIND_INPUT_FOCUSED, FindModelBoundToEditorModel } from '../../upstream/src/vs/editor/contrib/find/browser/findModel.js';
import { FindReplaceState } from '../../upstream/src/vs/editor/contrib/find/browser/findState.js';
import { createCodeEditorServices, instantiateTestCodeEditor, TestCodeEditor } from '../../upstream/src/vs/editor/test/browser/testCodeEditor.js';
import { instantiateTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';
import { IAccessibilityService } from '../../upstream/src/vs/platform/accessibility/common/accessibility.js';
import { IClipboardService } from '../../upstream/src/vs/platform/clipboard/common/clipboardService.js';
import { IConfigurationService } from '../../upstream/src/vs/platform/configuration/common/configuration.js';
import { IContextKey } from '../../upstream/src/vs/platform/contextkey/common/contextkey.js';
import { IContextViewService } from '../../upstream/src/vs/platform/contextview/browser/contextView.js';
import { IHoverService } from '../../upstream/src/vs/platform/hover/browser/hover.js';
import { ServiceCollection } from '../../upstream/src/vs/platform/instantiation/common/serviceCollection.js';
import { IKeybindingService } from '../../upstream/src/vs/platform/keybinding/common/keybinding.js';
import { INotificationService } from '../../upstream/src/vs/platform/notification/common/notification.js';
import { InMemoryStorageService, IStorageService, StorageScope, StorageTarget } from '../../upstream/src/vs/platform/storage/common/storage.js';
import { followBeforeTelling } from './editsWithinEdits.js';
import { correctModel, describeFind, doFindStep, logChanges, Step } from './findModel.js';
import { endQuietly } from './textModel.js';
import { correct } from './viewModel.js';

interface Input {
	texts: string[];
	isWindows: boolean;
	settings: Record<string, unknown>;
	clipboard: string;
	choices: boolean[];
	steps: Step[];
}

const choices = ['editor.isRegex', 'editor.wholeWord', 'editor.matchCase', 'editor.preserveCase'];
const needBox = ['closeFindWidget', 'editor.action.replaceOne', 'editor.action.replaceAll', 'editor.action.selectAllMatches'];

/** Where port/notes/find.md says that upstream is wrong, it is made to do what the port does. */
function correctController(controller: any, state: any): void {
	let isStarting = false;
	let isToggling = false;
	let escapes = false;
	const { change } = state;
	state.change = (changes: any, ...rest: unknown[]) => {
		// The model searches in a text with these line breaks.
		changes.searchString = changes.searchString?.replaceAll('\r\n', '\n');
		if (escapes && changes.searchString) {
			changes.searchString = escapeRegExpCharacters(changes.searchString);
		}
		if (isStarting && changes.searchScope) {
			// A cursor that selects nothing is no place to search in.
			changes.searchScope = changes.searchScope.filter((scope: Range) => !Range.isEmpty(scope));
		}
		if (changes.searchScope !== undefined) {
			controller.chosenScopes = changes.searchScope;
		}
		if (isToggling && changes.searchScope) {
			// The model takes the last line away, and would do it again when that is empty.
			changes.searchScope = changes.searchScope.map((scope: Range) => scope.endLineNumber > scope.startLineNumber
				? new Range(scope.startLineNumber, scope.startColumn, scope.endLineNumber + 1, 1) : scope);
		}
		if (changes.searchScope) {
			// Upstream takes one scope after another for the same,
			state._searchScope = null;
			controller.movedScopes = undefined;
		} else if (changes.searchScope === null && !state.searchScope) {
			// and none after none for another.
			delete changes.searchScope;
		}
		change.call(state, changes, ...rest);
	};
	const { _start, toggleSearchScope } = controller;
	controller._start = (options: any, newState: any) => {
		isStarting = true;
		// A scope moves with the text, also when the box begins anew. Upstream takes it where it was set.
		const scopes: Range[] | null | undefined = controller._model?._decorations.getFindScopes();
		controller.movedScopes = scopes?.map(scope => scope.startLineNumber === scope.endLineNumber ? scope
			: new Range(scope.startLineNumber, 1, scope.endLineNumber + 1, 1)) ?? scopes;
		escapes = options.seedSearchStringFromSelection === 'multiple' && state.isRegex;
		return _start.call(controller, options, newState).finally(() => {
			isStarting = escapes = false;
			controller.movedScopes = undefined;
		});
	};
	controller.toggleSearchScope = () => {
		isToggling = true;
		toggleSearchScope.call(controller);
		isToggling = false;
		// All of what is selected, also the break at its end, but not that of a single line
		const text = controller._editor.getModel();
		controller.chosenScopes = controller._editor.getSelections()?.map((it: Range) => it.endColumn === 1 && it.endLineNumber === it.startLineNumber + 1
			? new Range(it.startLineNumber, it.startColumn, it.startLineNumber, text.getLineMaxColumn(it.startLineNumber)) : it)
			.filter((it: Range) => !Range.isEmpty(it));
	};
}

/** The corrections of the model hold from its first search on. */
function withCorrectedModels(movedScopes: () => Range[] | null | undefined): () => void {
	const prototype = FindModelBoundToEditorModel.prototype as any;
	const { research } = prototype;
	const corrected = new WeakSet();
	prototype.research = function (moveCursor: boolean, scopes?: Range[] | null) {
		if (corrected.has(this)) {
			return research.call(this, moveCursor, scopes);
		}
		corrected.add(this);
		correctModel(this, this._state, this._editor);
		const moved = movedScopes();
		return this.research(moveCursor, moved === undefined ? scopes : moved);
	};
	return () => prototype.research = research;
}

/** What a scenario has more than the find box. */
export interface Extension {
	/** Returns whether the step is one of its own. */
	doStep(step: Step): boolean;
	/** The keyboard goes to a field of the box or, without one, to the text. */
	onFocus(field: string | null): void;
	describe(): unknown;
	dispose(): void;
}

export async function findController(input: Input, extend?: (editor: TestCodeEditor, controller: any, focus: (field: string | null) => void, services: any) => Extension): Promise<unknown> {
	const store = new DisposableStore();
	const log: unknown[] = [];
	let clipboard = input.clipboard;
	const storage = store.add(new InMemoryStorageService());
	choices.forEach((name, i) => storage.store(name, input.choices[i], StorageScope.WORKSPACE, StorageTarget.MACHINE));
	const nothing: any = {};
	const services = createCodeEditorServices(store, new ServiceCollection(
		[IStorageService, storage],
		[IClipboardService, { readFindText: async () => clipboard, writeFindText: async (text: string) => { clipboard = text; } } as any],
		[IAccessibilityService, nothing], [IConfigurationService, nothing], [IContextViewService, nothing], [IHoverService, nothing],
		[IKeybindingService, nothing], [INotificationService, { prompt: () => { } } as any],
	));
	const texts = input.texts.map(value => {
		const text = store.add(instantiateTextModel(services, value, null, {
			bracketColorizationOptions: { enabled: false, independentColorPoolPerBracketType: false },
		}));
		endQuietly(text);
		followBeforeTelling(text);
		return text;
	});
	if (input.isWindows) {
		texts[0].setEOL(EndOfLineSequence.CRLF);
	}
	let controller: any;
	let extension: Extension | undefined;
	const restore = withCorrectedModels(() => controller.movedScopes);
	try {
		const editor = store.add(instantiateTestCodeEditor(services, texts[0], input.settings)) as unknown as TestCodeEditor;
		correct(editor.getViewModel() as any);
		// Before the controller hears of another text.
		store.add(editor.onDidChangeModel(() => editor.getModel() && correct(editor.getViewModel() as any)));

		let isInFindField: IContextKey<boolean>;
		const focus = (name: string | null) => isInFindField.set(name === 'find');
		const ask = (name: string) => {
			// Without a text the box does not open, and upstream gives the focus to its field all the same.
			if (editor.getModel()) {
				log.push(`focus ${name}`);
				focus(name);
				extension?.onFocus(name);
			}
		};
		(FindController.prototype as any)._createFindWidget = function () {
			this._widget = {
				focusFindInput: () => ask('find'),
				focusReplaceInput: () => ask('replace'),
				highlightFindOptions: () => { },
			};
			this._findOptionsWidget = { highlightFindOptions: () => { } };
		};
		controller = editor.registerAndInstantiateContribution(FindController.ID, FindController);
		isInFindField = CONTEXT_FIND_INPUT_FOCUSED.bindTo(controller._contextKeyService);
		editor.focus = () => { log.push('focus text'); focus(null); extension?.onFocus(null); };
		const state: FindReplaceState = controller.getState();
		correctController(controller, state);
		extension = extend?.(editor, controller, focus, services);
		store.add(logChanges(state, log));

		const commands = new Map<string, EditorAction | EditorCommand>();
		for (const action of EditorExtensionsRegistry.getEditorActions()) {
			commands.set(action.id, action);
		}
		const run = ([name, ...args]: Step): unknown => {
			if (extension?.doStep([name, ...args])) {
				return undefined;
			}
			switch (name) {
				case 'run': {
					const [id, json] = args;
					if (needBox.includes(id) && !state.isRevealed) {
						return undefined;
					}
					const command = commands.get(id);
					return services.invokeFunction(accessor => command instanceof EditorAction
						? command.run(accessor, editor as any, json ?? {})
						: EditorExtensionsRegistry.getEditorCommand(id).runEditorCommand(accessor, editor as any, undefined));
				}
				case 'focus': return focus(args[0]);
				case 'clipboard': return clipboard = args[0];
				case 'show': {
					// The editor gives itself the focus back, which is not from here.
					const { length } = log;
					const field = isInFindField.get();
					editor.setModel(args[0] === null ? null : texts[args[0]]);
					focus(field ? 'find' : null);
					editor.getViewModel()?.setHasFocus(editor.hasTextFocus());
					log.splice(length, log.length, ...log.slice(length).filter(entry => entry !== 'focus text'));
					return undefined;
				}
				case 'wait': return controller._model?._updateDecorationsScheduler.flush();
				default: return editor.getModel() && doFindStep(editor, state, [name, ...args]);
			}
		};
		const describe = () => [
			choices.map(name => storage.getBoolean(name, StorageScope.WORKSPACE, false)),
			[state.isRevealed, state.isReplaceRevealed],
			[state.searchString, state.replaceString],
			[state.isRegex, state.wholeWord, state.matchCase, state.preserveCase],
			clipboard,
			...editor.getModel() ? [describeFind(editor, state, log)] : [],
			...extension ? [extension.describe()] : [],
		];
		const result = [describe()];
		for (const step of input.steps) {
			await run(step);
			// What was not waited for, such as the clipboard
			for (let i = 0; i < 10; i++) {
				await undefined;
			}
			result.push(describe());
		}
		return result;
	} finally {
		extension?.dispose();
		restore();
		store.dispose();
	}
}
