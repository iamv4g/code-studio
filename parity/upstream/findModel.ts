import './browserStandIns.js';
import { DisposableStore, IDisposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { EndOfLineSequence, FindMatch, ITextModel } from '../../upstream/src/vs/editor/common/model.js';
import { SearchParams, TextModelSearch } from '../../upstream/src/vs/editor/common/model/textModelSearch.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { FindModelBoundToEditorModel, MATCHES_LIMIT } from '../../upstream/src/vs/editor/contrib/find/browser/findModel.js';
import { FindReplaceState, INewFindReplaceState } from '../../upstream/src/vs/editor/contrib/find/browser/findState.js';
import { createCodeEditorServices, instantiateTestCodeEditor, TestCodeEditor } from '../../upstream/src/vs/editor/test/browser/testCodeEditor.js';
import { createTextModel, instantiateTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';
import { describeSelection } from './cursors.js';
import { followBeforeTelling } from './editsWithinEdits.js';
import { endQuietly } from './textModel.js';
import { correct } from './viewModel.js';

export type Step = [string, ...any[]];
export type Change = Omit<INewFindReplaceState, 'searchScope'> & {
	searchScope?: number[][]; isRegexOverride?: any; wholeWordOverride?: any; matchCaseOverride?: any;
};

interface Input {
	text: string;
	isWindows: boolean;
	settings: Record<string, unknown>;
	start: Change;
	steps: Step[];
}

export const parts = [
	'searchString', 'replaceString', 'isRevealed', 'isReplaceRevealed', 'isRegex', 'wholeWord', 'matchCase', 'preserveCase', 'searchScope',
	'matchesPosition', 'matchesCount', 'currentMatch', 'loop',
];

/** Where port/notes/find.md says that upstream is wrong, it is made to do what the port does. */
export function correctModel(model: any, state: any, editor: TestCodeEditor): void {
	const decorations = model._decorations;
	const text = editor.getModel()!;

	// When all of the text is another one, there is no scope in it, and the state says so.
	model._toDispose.add(text.onDidChangeContent(e => {
		if (e.isFlush && state.searchScope) {
			state.change({ searchScope: null }, false);
		}
	}));

	// A move, or a replacement, right after an edit does not wait for the new marks.
	for (const name of ['moveToNextMatch', 'moveToPrevMatch', 'moveToMatch', 'replace', 'replaceAll', 'selectAllMatches']) {
		const run = model[name];
		model[name] = (...args: unknown[]) => {
			model._updateDecorationsScheduler.flush();
			run.apply(model, args);
		};
	}
	// Nor does a search that has been done meanwhile wait. A scope is made of whole lines once; upstream takes its last line
	// away with each search if that is empty. And scopes that share some text are one.
	const { research } = model;
	model.research = (moveCursor: boolean, newScopes?: Range[] | null) => {
		model._updateDecorationsScheduler.cancel();
		const scopes: Range[] | null = newScopes === undefined ? decorations.getFindScopes() : newScopes;
		const isWhole = (range: Range) => range.startLineNumber !== range.endLineNumber;
		// A scope can have been set before the last lines went, for which upstream would throw.
		const lines = scopes?.map(range => {
			const end = Math.min(range.endLineNumber - (newScopes && range.endColumn === 1 ? 1 : 0), text.getLineCount());
			return isWhole(range) ? new Range(Math.min(range.startLineNumber, end), 1, end, text.getLineMaxColumn(end)) : text.validateRange(range);
		});
		const joined: Range[] = [];
		for (let range of lines ?? []) {
			for (let i; (i = joined.findIndex(other =>
				Range.areIntersecting(other, range) || other.containsRange(range) || range.containsRange(other))) >= 0;) {
				range = Range.plusRange(range, joined.splice(i, 1)[0]);
			}
			joined.push(range);
		}
		// So that upstream takes just the line away that is too much
		const kept = joined.map(range => isWhole(range) ? new Range(range.startLineNumber, 1, range.endLineNumber + 1, 1) : range);
		research.call(model, moveCursor, scopes && kept);
	};

	// The match that is selected counts, not one that only touches it. The marks are looked through as they are.
	decorations.getCurrentMatchesPosition = (range: Range) => {
		const matches: Range[] = decorations._decorations.map((id: string) => text.getDecorationRange(id));
		const index = matches.findIndex(match => match.equalsRange(range));
		return 1 + (index >= 0 ? index : matches.findIndex(match => Range.areIntersectingOrTouching(match, range)));
	};

	// Not as many in each scope: the marks are those of the first matches.
	const { _findMatches } = model;
	model._findMatches = (scopes: Range[] | null, captureMatches: boolean, limit: number) =>
		_findMatches.call(model, scopes, captureMatches, limit).slice(0, limit);

	// Both look into all scopes, not into the first alone, and find there what is marked.
	const all = (): FindMatch[] => model._findMatches(decorations.getFindScopes(), true, 1 << 30)
		.sort((a: FindMatch, b: FindMatch) => Range.compareRangesUsingStarts(a.range, b.range));
	const { _getNextMatch, _moveToPrevMatch } = model;
	model._getNextMatch = (after: Position, captureMatches: boolean, forceMove: boolean) => {
		if (!decorations.getFindScopes()) {
			if (state.wholeWord && !state.isRegex) {
				// The search for a plain text does not see what is before the cursor.
				const params = new SearchParams(state.searchString, false, state.matchCase, editor.getOption(EditorOption.wordSeparators));
				return TextModelSearch.findNextMatch(text as any, params, after, captureMatches);
			}
			return _getNextMatch.call(model, after, captureMatches, forceMove);
		}
		// Upstream's search for a text without scopes, in each scope as if it were a text.
		const scopes: Range[] = decorations.getFindScopes().sort(Range.compareRangesUsingStarts);
		const params = new SearchParams(
			state.searchString, state.isRegex, state.matchCase, state.wholeWord ? editor.getOption(EditorOption.wordSeparators) : null);
		const nextIn = (scope: Range, from: Position): FindMatch | null => {
			const part = createTextModel(text.getValueInRange(scope));
			try {
				const { lineNumber, column } = scope.getStartPosition();
				const start = new Position(from.lineNumber - lineNumber + 1, from.lineNumber === lineNumber ? from.column - column + 1 : from.column);
				const match = TextModelSearch.findNextMatch(part, params, start, captureMatches);
				if (!match || match.range.getStartPosition().isBefore(start)) {
					return null;
				}
				const back = (line: number, at: number): [number, number] => [line + lineNumber - 1, line === 1 ? at + column - 1 : at];
				const { startLineNumber, startColumn, endLineNumber, endColumn } = match.range;
				return new FindMatch(new Range(...back(startLineNumber, startColumn), ...back(endLineNumber, endColumn)), match.matches);
			} finally {
				part.dispose();
			}
		};
		const next = (from: Position) => {
			const behind = scopes.filter(scope => !scope.getEndPosition().isBefore(from));
			const starts = [
				...behind.map((scope): [Range, Position] => [scope, scope.getStartPosition().isBefore(from) ? from : scope.getStartPosition()]),
				...scopes.map((scope): [Range, Position] => [scope, scope.getStartPosition()]),
			];
			for (const [scope, start] of starts) {
				const match = nextIn(scope, start);
				if (match) {
					return match;
				}
			}
			return null;
		};
		const match = next(after);
		return forceMove && match?.range.isEmpty() && match.range.getStartPosition().equals(after) ? next(model._nextSearchPosition(after)) : match;
	};
	model._moveToPrevMatch = (before: Position) => {
		if (!state.canNavigateBack() || decorations.getCount() < MATCHES_LIMIT) {
			_moveToPrevMatch.call(model, before);
			return;
		}
		const matches = all().reverse();
		const match = matches.find(({ range }) => !before.isBefore(range.getEndPosition())) ?? matches[0];
		if (match) {
			model._setCurrentFindMatch(match.range);
		}
	};

	// All matches are replaced in the same way, however many there are.
	model._largeReplaceAll = () => model._regularReplaceAll(null);

	// The search goes on behind the new text, also if that ends on another line.
	const { _executeEditorCommand, replace } = model;
	const { setStartPosition } = decorations;
	model.replace = () => {
		let hasReplaced = false;
		model._executeEditorCommand = (...args: unknown[]) => {
			hasReplaced = true;
			_executeEditorCommand.apply(model, args);
		};
		decorations.setStartPosition = (position: Position) =>
			setStartPosition.call(decorations, hasReplaced ? editor.getSelection()!.getEndPosition() : position);
		replace.call(model);
		model._executeEditorCommand = _executeEditorCommand;
		decorations.setStartPosition = setStartPosition;
	};
}

export function logChanges(state: FindReplaceState, log: unknown[]): IDisposable {
	return state.onFindReplaceStateChange(e => log.push(
		[...parts.filter(part => (e as any)[part]), e.moveCursor, e.updateHistory].sort((a, b) => String(a) < String(b) ? -1 : 1)));
}

function toRange(text: ITextModel, [line, column, endLine, endColumn]: number[]): Range {
	return text.validateRange(new Range(line, column, endLine, endColumn));
}

export function changeState(state: FindReplaceState, text: ITextModel, { searchScope, ...rest }: Change, moveCursor: boolean): void {
	rest = { ...rest };
	for (const name of ['isRegexOverride', 'wholeWordOverride', 'matchCaseOverride'] as const) {
		if (rest[name] !== undefined) {
			rest[name] = rest[name] ? 1 /* FindOptionOverride.True */ : 2 /* FindOptionOverride.False */;
		}
	}
	const scope = searchScope?.map(json => toRange(text, json));
	if (scope?.length) {
		// Upstream takes one scope after another for the same.
		state['_searchScope'] = null;
		state.change({ ...rest, searchScope: scope }, moveCursor);
	} else if (scope && state.searchScope) {
		// And none after none for another.
		state.change({ ...rest, searchScope: null }, moveCursor);
	} else {
		state.change(rest, moveCursor);
	}
}

/** What the user sees, and what was written into `log` since the last time. */
export function describeFind(editor: TestCodeEditor, state: FindReplaceState, log: unknown[]): unknown {
	const text = editor.getModel()!;
	return [
		log.splice(0),
		state.matchesPosition, state.matchesCount, String(state.currentMatch), state.canNavigateBack(), state.canNavigateForward(),
		editor.getSelections()!.map(describeSelection), text.getValue(),
		text.getAllDecorations().filter(({ options }) => options.description.includes('find'))
			// The one that the cursor left keeps its look of a few matches here.
			.map(({ options, range }) => `${options.description.replace('-no-overview', '')} ${range}`).sort(),
	];
}

/** What can happen to the text, the cursors and the state. */
export function doFindStep(editor: TestCodeEditor, state: FindReplaceState, [name, ...args]: Step): unknown {
	const text = editor.getModel()!;
	switch (name) {
		case 'change': return changeState(state, text, args[0], args[1]);
		case 'select': {
			const selections = args[0].map((json: number[]) => toRange(text, json)).map((range: Range) => Selection.fromRange(range, 0));
			return editor.getViewModel()!.setSelections('api', selections, args[1] ? CursorChangeReason.Explicit : CursorChangeReason.NotSet);
		}
		case 'type': return editor.trigger('keyboard', 'type', { text: args[0] });
		case 'edit': return void text.applyEdits([{ range: toRange(text, args[0]), text: args[1] }]);
		case 'set': return text.setValue(args[0]);
		case 'undo': return void text.undo();
	}
	return undefined;
}

export function findModel(input: Input): unknown {
	const store = new DisposableStore();
	const log: unknown[] = [];
	const services = createCodeEditorServices(store);
	const text = store.add(instantiateTextModel(services, input.text, null, {
		bracketColorizationOptions: { enabled: false, independentColorPoolPerBracketType: false },
	}));
	endQuietly(text);
	followBeforeTelling(text);
	if (input.isWindows) {
		text.setEOL(EndOfLineSequence.CRLF);
	}
	const editor = store.add(instantiateTestCodeEditor(services, text, input.settings)) as unknown as TestCodeEditor;
	correct(editor.getViewModel() as any);
	const state = store.add(new FindReplaceState());
	store.add(logChanges(state, log));
	const describe = () => describeFind(editor, state, log);

	changeState(state, text, input.start, false);
	// The first search waits for the corrections.
	const prototype = FindModelBoundToEditorModel.prototype as any;
	const { research } = prototype;
	prototype.research = () => { };
	const model = new FindModelBoundToEditorModel(editor as any, state);
	prototype.research = research;
	correctModel(model, state, editor);
	model['research'](false, state.searchScope);
	const run = ([name, ...args]: Step) => {
		switch (name) {
			case 'next': return model.moveToNextMatch();
			case 'previous': return model.moveToPrevMatch();
			case 'replace': return model.replace();
			case 'replaceAll': return model.replaceAll();
			case 'selectAll': return model.selectAllMatches();
			case 'go': return model.moveToMatch(args[0]);
			case 'wait': return model['_updateDecorationsScheduler'].flush();
			default: return doFindStep(editor, state, [name, ...args]);
		}
	};
	try {
		const result = [describe(), ...input.steps.map(step => {
			run(step);
			return describe();
		})];
		model.dispose();
		return [...result, describe()];
	} finally {
		store.dispose();
	}
}
