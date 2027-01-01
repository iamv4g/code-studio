import './browserStandIns.js';
import { escapeRegExpCharacters } from '../../upstream/src/vs/base/common/strings.js';
import { EditorExtensionsRegistry } from '../../upstream/src/vs/editor/browser/editorExtensions.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { MultiCursorSelectionController, SelectionHighlighter } from '../../upstream/src/vs/editor/contrib/multicursor/browser/multicursor.js';
import { ILanguageFeaturesService } from '../../upstream/src/vs/editor/common/services/languageFeatures.js';
import { TestCodeEditor } from '../../upstream/src/vs/editor/test/browser/testCodeEditor.js';
import { Extension, findController } from './findController.js';
import { Step } from './findModel.js';

const isEmptyBox = (state: any) => !state.isRevealed || !state.searchString;

/** Where port/notes/cursor.md says that upstream is wrong, it is made to do what the port does. */
function correctSessions(controller: any, find: any, editor: TestCodeEditor): void {
	const state = find.getState();
	const { _beginSessionIfNeeded, _endSession, _setSelections, selectAll, addSelectionToNextFindMatch } = controller;

	/** The match of the find box, in its scopes and also of an expression. */
	const matchOfBox = (from: Position, isNext: boolean): Selection | null => {
		let result: Selection | null = null;
		const model = find._model;
		const { _setCurrentFindMatch } = model;
		model._updateDecorationsScheduler.flush();
		model._setCurrentFindMatch = ({ startLineNumber, startColumn, endLineNumber, endColumn }: Range) =>
			result = new Selection(startLineNumber, startColumn, endLineNumber, endColumn);
		// It begins again at the other end of the text, whatever the box does.
		const { _loop } = state;
		state._loop = true;
		try {
			isNext ? model._moveToNextMatch(from) : model._moveToPrevMatch(from);
		} finally {
			model._setCurrentFindMatch = _setCurrentFindMatch;
			state._loop = _loop;
		}
		return result;
	};

	// With another text the find box hears of it first. The editor loses the focus before it tells anybody.
	controller._endSession = () => controller.isShowing || _endSession.call(controller);

	controller._beginSessionIfNeeded = () => {
		if (controller._session) {
			return;
		}
		let isOfBox = !editor.hasTextFocus() && !isEmptyBox(state);
		const { change } = state;
		// An expression in the box finds what is selected, letter by letter.
		// What comes from the box is there already.
		state.change = (changes: any, ...rest: unknown[]) => isOfBox || change.call(state, state.isRegex && !('isRegexOverride' in changes)
			? { ...changes, searchString: escapeRegExpCharacters(changes.searchString) } : changes, ...rest);
		_beginSessionIfNeeded.call(controller, find);
		state.change = change;
		controller.onBegun?.();
		const session = controller._session;
		if (!session) {
			return;
		}
		// What was selected in another text says nothing about this one.
		controller._sessionDispose.add(editor.onDidChangeModel(() => {
			controller.isShowing = false;
			controller._endSession();
		}));
		if (isOfBox) {
			// What is in the box is looked for, also after a change of it.
			controller._sessionDispose.add(state.onFindReplaceStateChange((e: any) => {
				if (isOfBox && e.isRevealed && !state.isRegex) {
					isOfBox = false;
					controller.onLeftBox?.();
				} else if (isOfBox && (e.isRevealed || e.searchString || e.isRegex) && controller._session === session) {
					controller._endSession();
				}
			}));
		}
		const { _getNextMatch, _getPreviousMatch } = session;
		session.isOfBox = () => isOfBox;
		const last = () => editor.getSelections()!.at(-1)!;
		session._getNextMatch = () => isOfBox ? matchOfBox(last().getEndPosition(), true) : _getNextMatch.call(session);
		session._getPreviousMatch = () => isOfBox ? matchOfBox(last().getStartPosition(), false) : _getPreviousMatch.call(session);
	};

	controller.selectAll = () => {
		const before = state._searchScope;
		const isOfBox = controller._session ? controller._session.isOfBox?.() : !editor.hasTextFocus() && !isEmptyBox(state);
		if (find._model) {
			const isOfExpression = state.isRegex && !isEmptyBox(state)
				&& (!editor.hasTextFocus() || editor.getOption(EditorOption.selectedTextMatchMode) === 'findOptions');
			if (isOfBox || isOfExpression) {
				find._model._updateDecorationsScheduler.flush();
			}
			// The scopes have moved with the text, and the search that a session begins with can move them too.
			controller.onBegun = () => state._searchScope = find._model._decorations.getFindScopes();
			controller.onBegun();
		} else if (before) {
			state._searchScope = find.chosenScopes;
		}
		controller._setSelections = (selections: Selection[]) => {
			// The match that is selected counts more than one that only touches it, and the others keep their order.
			const own = editor.getSelection()!;
			if (controller._session) {
				controller._session.currentMatch = null;
			}
			selections.sort(Range.compareRangesUsingStarts);
			const at = [selections.findIndex(it => Range.equalsRange(it, own)), selections.findIndex(it => it.intersectRanges(own))].find(i => i >= 0) ?? 0;
			_setSelections.call(controller, [selections[at], ...selections.filter((_, i) => i !== at)]);
		};
		selectAll.call(controller, find);
		controller.onBegun = undefined;
		delete controller._setSelections;
		state._searchScope = before;
	};
	controller.addSelectionToNextFindMatch = () => addSelectionToNextFindMatch.call(controller, find);
}

/** The same for the marks. */
function createHighlighter(services: any, controller: any, find: any, editor: any): any {
	const state = find.getState();
	const isOfBox = () => controller._session ? controller._session.isOfBox?.() : !editor.hasTextFocus() && !isEmptyBox(state);
	const { onFindReplaceStateChange } = state;
	// What the box has found changes nothing.
	state.onFindReplaceStateChange = (listener: any) => onFindReplaceStateChange.call(state, (e: any) =>
		(e.searchString || e.isRevealed || e.isRegex || e.wholeWord || e.matchCase) && listener(e));
	const { _createState } = SelectionHighlighter as any;
	(SelectionHighlighter as any)._createState = (...args: unknown[]) => {
		const selections: Selection[] = editor.getSelections() ?? [];
		if (isOfBox() || selections[0]?.isEmpty()) {
			return null;
		}
		const { getSelections } = editor;
		if (!controller._session && selections.length > 1) {
			// Compared as the next match will be looked for, not as the box does.
			const mode = editor.getOption(EditorOption.selectedTextMatchMode);
			const matchCase = mode === 'findOptions' ? state.matchCase : mode === 'caseSensitive';
			const texts = selections.map(it => editor.getModel().getValueInRange(it)).map(it => matchCase ? it : it.toLowerCase());
			if (texts.some(it => !it || it !== texts[0])) {
				return null;
			}
			editor.getSelections = () => [selections[0]];
		}
		try {
			return _createState(...args);
		} finally {
			editor.getSelections = getSelections;
		}
	};
	const highlighter = services.createInstance(SelectionHighlighter, editor);
	state.onFindReplaceStateChange = onFindReplaceStateChange;
	// What was looked for in the session can be another text than that of the selection.
	const { _endSession } = controller;
	controller._endSession = () => {
		const hadSession = !!controller._session;
		_endSession.call(controller);
		if (hadSession && !controller._session) {
			highlighter._update();
		}
	};
	controller.onLeftBox = () => highlighter._update();
	const { set } = highlighter._decorations;
	// No mark shares some text with a selection.
	highlighter._decorations.set = (all: any[]) => set.call(highlighter._decorations, all.filter(({ range }) =>
		!editor.getSelections().some((it: Selection) => !it.isEmpty() && Range.areIntersecting(it, range))));
	const { dispose } = highlighter;
	highlighter.dispose = () => {
		dispose.call(highlighter);
		(SelectionHighlighter as any)._createState = _createState;
	};
	return highlighter;
}

const extend = (hasSymbolMarks: boolean) => (editor: TestCodeEditor, find: any, focus: (field: string | null) => void, services: any): Extension => {
	const controller = editor.registerAndInstantiateContribution(MultiCursorSelectionController.ID, MultiCursorSelectionController) as any;
	correctSessions(controller, find, editor);
	// Upstream's session hears of a move after the highlighter, which then looks for what was selected before.
	const early = editor.onDidChangeCursorSelection(() => controller._ignoreSelectionChange || controller._endSession());
	const highlighter = createHighlighter(services, controller, find, editor);
	// Upstream waits for something else to happen.
	const optionsListener = editor.onDidChangeConfiguration(() => highlighter._update());
	const focusListeners = [editor.onDidFocusEditorText, editor.onDidBlurEditorText].map(it => it(() => highlighter._update()));
	let isTextNew = false;
	const contentListener = editor.onDidChangeModelContent(() => isTextNew = true);
	// One that runs at once has seen the new text, so that none is planned any more.
	const { _update } = highlighter;
	highlighter._update = () => {
		isTextNew = false;
		_update.call(highlighter);
	};
	const symbols = hasSymbolMarks ? services.get(ILanguageFeaturesService).documentHighlightProvider.register('*', {} as any) : undefined;
	const actions = new Map([...EditorExtensionsRegistry.getEditorActions()].map(action => [action.id, action]));
	const enter = (field: string | null) => {
		editor.setHasTextFocus(field === null);
		editor.getViewModel()?.setHasFocus(field === null);
	};
	return {
		doStep([name, ...args]: Step): boolean {
			controller.isShowing = name === 'show';
			switch (name) {
				case 'multicursor':
					if (editor.getModel()) {
						(actions.get(args[0]) as any)._run(controller, find);
					}
					return true;
				case 'options':
					editor.updateOptions(args[0]);
					return true;
				case 'wait':
					// What an update was planned for without a change of the text has been seen already.
					isTextNew ? highlighter.updateSoon.flush() : highlighter.updateSoon.cancel();
					return false;
				case 'enter':
					focus(args[0]);
					enter(args[0]);
					return true;
				default:
					return false;
			}
		},
		onFocus: enter,
		describe: () => [
			editor.hasTextFocus(),
			...editor.getModel() ? [editor.getModel()!.getAllDecorations().filter(({ options }) => options.description.startsWith('selection-highlight'))
				.map(({ options, range }) => `${options.description} ${range}`).sort()] : [],
		],
		dispose: () => {
			controller.isShowing = false;
			early.dispose();
			contentListener.dispose();
			optionsListener.dispose();
			focusListeners.forEach(it => it.dispose());
			highlighter.dispose();
			symbols?.dispose();
		},
	};
};

export const multicursor = (input: any): Promise<unknown> => findController(input, extend(input.hasSymbolMarks));
