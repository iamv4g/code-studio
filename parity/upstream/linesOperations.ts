import './browserStandIns.js';
import { Disposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { ICodeEditor } from '../../upstream/src/vs/editor/browser/editorBrowser.js';
import { EditorAction, EditorExtensionsRegistry } from '../../upstream/src/vs/editor/browser/editorExtensions.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { ISingleEditOperation } from '../../upstream/src/vs/editor/common/core/editOperation.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection, SelectionDirection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { ICommand } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { ILanguageConfigurationService } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { WordOperations } from '../../upstream/src/vs/editor/common/cursor/cursorWordOperations.js';
import { IWordAtPosition } from '../../upstream/src/vs/editor/common/core/wordHelper.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { EditSources } from '../../upstream/src/vs/editor/common/textModelEditSource.js';
import { ViewModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelImpl.js';
import '../../upstream/src/vs/editor/contrib/linesOperations/browser/linesOperations.js';
import { SortLinesCommand } from '../../upstream/src/vs/editor/contrib/linesOperations/browser/sortLinesCommand.js';
import { replaceEachUnderscore } from './changeCase.js';
import { IConfigurationService } from '../../upstream/src/vs/platform/configuration/common/configuration.js';
import { ServicesAccessor } from '../../upstream/src/vs/platform/instantiation/common/instantiation.js';
import { describeSelection } from './cursors.js';
import { createModel, createViewModel } from './cursorSetup.js';
import { createTwoLanguages, indentationLanguages, twoLanguageNames, twoLanguagesTokenizer } from './indentation.js';
import './collation.js';
import './undoWithoutChange.js';

interface Input {
	lines: string[];
	eol: string;
	languages: [number, number];
	tabSize: number;
	indentSize: number;
	insertSpaces: boolean;
	options: Record<string, unknown>;
	tokenized: number;
	trimsStrings?: boolean;
	steps: [string, any][];
}

const actions = new Map<string, EditorAction>([...EditorExtensionsRegistry.getEditorActions()].map(action => [action.id, action]));

/** Selections with a line in common as one, and which of them are in it. The edits of upstream overlap for these. */
function blocksOf(selections: Selection[], isEndLeftOut: boolean): { selection: Selection; members: number[]; end: number }[] {
	const blocks: { selection: Selection; members: number[]; end: number }[] = [];
	const order = selections.map((_, i) => i).sort((a, b) => Range.compareRangesUsingStarts(selections[a], selections[b]));
	for (const i of order) {
		const selection = selections[i];
		const end = selection.endLineNumber - (isEndLeftOut && !selection.isSingleLine() && selection.endColumn === 1 ? 1 : 0);
		const last = blocks.at(-1);
		if (last && last.end >= selection.startLineNumber) {
			const isLater = last.selection.getEndPosition().isBefore(selection.getEndPosition());
			last.selection = Selection.fromPositions(last.selection.getStartPosition(), isLater ? selection.getEndPosition() : last.selection.getEndPosition());
			last.members.push(i);
			last.end = Math.max(last.end, end);
		} else {
			blocks.push({ selection, members: [i], end });
		}
	}
	return blocks;
}

// What VS Code gets wrong with these actions, and what the port does; port/notes/cursor.md has the cases, "Lines". Upstream
// gets the selections in a form in which it is right, or its cursors are put where the text went.
/** The lines to sort, and the cursor whose command does it. Upstream does nothing at all if some of them are in order. */
function blocksToSort(selections: Selection[], model: TextModel, descending: boolean): { selection: Selection; member: number }[] {
	const line = selections[0].startLineNumber;
	if (selections.every(selection => selection.isSingleLine() && selection.startLineNumber === line)) {
		return [{ selection: selections[0], member: 0 }];
	}
	return blocksOf(selections, true).map(({ selection, members, end }) => ({
		selection: members.length === 1 ? selection : new Selection(selection.startLineNumber, 1, end, model.getLineMaxColumn(end)),
		member: members[0],
	})).filter(({ selection }) => SortLinesCommand.canRun(model, selection, descending));
}

/** If all lines are in order these are the selections as they are, for which upstream does nothing. */
function selectionsToSort(selections: Selection[], model: TextModel, descending: boolean): Selection[] {
	const blocks = blocksToSort(selections, model, descending);
	return blocks.length === 0 ? selections : blocks.map(block => block.selection);
}

const selectionsFor: Record<string, (selections: Selection[], model: TextModel) => Selection[]> = {
	'editor.action.removeDuplicateLines': selections => blocksOf(selections, false).map(block => block.selection),
	'editor.action.reverseLines': selections => blocksOf(selections, true).map(block => block.selection),
	'editor.action.sortLinesAscending': (selections, model) => selectionsToSort(selections, model, false),
	'editor.action.sortLinesDescending': (selections, model) => selectionsToSort(selections, model, true),
	'editor.action.deleteLines': selections => {
		// One inside of another ends the other one there.
		const blocks = selections.map(selection => ({
			startLineNumber: selection.startLineNumber,
			endLineNumber: selection.endLineNumber - (selection.isSingleLine() || selection.endColumn > 1 ? 0 : 1),
			positionColumn: selection.positionColumn,
		})).sort((a, b) => a.startLineNumber - b.startLineNumber || a.endLineNumber - b.endLineNumber);
		let end = 0;
		return blocks.map(block => ({ ...block, endLineNumber: end = Math.max(end, block.endLineNumber) })) as unknown as Selection[];
	},
	'editor.action.joinLines': (selections, model) => {
		const result: Selection[] = [];
		for (const selection of selections.sort(Range.compareRangesUsingStarts)) {
			const previous = result.at(-1);
			// The edits of two overlap if one within a line is followed by one in the next line.
			const lastLine = previous && previous.endLineNumber + (previous.isSingleLine() ? 1 : 0);
			if (previous && selection.startLineNumber <= lastLine! && !(previous.isEmpty() && selection.startLineNumber === previous.endLineNumber)) {
				result.pop();
				const end = previous.getEndPosition().isBefore(selection.getEndPosition()) ? selection.getEndPosition() : previous.getEndPosition();
				result.push(Selection.fromPositions(previous.getStartPosition(), end));
			} else {
				result.push(selection);
			}
		}
		return result.map(selection => {
			// An end in the white space that goes away is where the text begins.
			const { endLineNumber: line, endColumn } = selection;
			const firstColumn = model.getLineFirstNonWhitespaceColumn(line) || model.getLineMaxColumn(line);
			return selection.isSingleLine() || endColumn >= firstColumn ? selection : Selection.fromPositions(selection.getStartPosition(), new Position(line, firstColumn));
		});
	},
};

/** The words of the cursors and the selections, those that overlap as one: the edits of upstream overlap for these. */
function rangesWithWords(selections: Selection[], getWord: (position: Position) => IWordAtPosition | null): Selection[] {
	const ranges: Range[] = [];
	for (const selection of selections) {
		const word = selection.isEmpty() ? getWord(selection.getPosition()) : null;
		if (word || !selection.isEmpty()) {
			ranges.push(word ? new Range(selection.positionLineNumber, word.startColumn, selection.positionLineNumber, word.endColumn) : selection);
		}
	}
	const result: Range[] = [];
	for (const range of ranges.sort(Range.compareRangesUsingStarts)) {
		const last = result.at(-1);
		if (last && Range.areIntersecting(last, range)) {
			result[result.length - 1] = last.plusRange(range);
		} else {
			result.push(range);
		}
	}
	return result.map(range => Selection.fromRange(range, SelectionDirection.LTR));
}

// Upstream leaves out each second underscore of `a_b_c_d`.
replaceEachUnderscore();

/** Where `position` is after `ranges` were deleted, which are sorted and do not touch. */
function moveWithDeleted(position: Position, ranges: Range[]): Position {
	let { lineNumber, column } = position;
	for (const range of ranges.filter(range => range.getEndPosition().isBeforeOrEqual(position)).reverse()) {
		if (range.endLineNumber === lineNumber) {
			column += range.startColumn - range.endColumn;
		}
		lineNumber -= range.endLineNumber - range.startLineNumber;
		if (range.endLineNumber === position.lineNumber) {
			position = range.getStartPosition();
		}
	}
	return new Position(lineNumber, column);
}

/** Runs an action by its id in an editor that has only what the actions ask for. The benchmark uses it too. */
export function createLinesEditor(model: TextModel, configuration: IEditorConfiguration, viewModel: ViewModel, service: ILanguageConfigurationService, trimsStrings = true): (id: string, args?: unknown) => void {
	const isReadOnly = configuration.options.get(EditorOption.readOnly);
	const pushUndoStop = () => {
		if (!isReadOnly) {
			model.pushStackElement();
		}
	};
	let running = '';
	const editor = {
		hasModel: () => true,
		getModel: () => model,
		getSelections: () => {
			const selections = viewModel.getSelections();
			if (running.startsWith('editor.action.transformTo')) {
				return rangesWithWords(selections, position => editor.getConfiguredWordAtPosition(position));
			}
			return selectionsFor[running]?.(selections, model) ?? selections;
		},
		getConfiguredWordAtPosition: (position: Position) => WordOperations.getWordAtPosition(model, configuration.options.get(EditorOption.wordSeparators), configuration.options.get(EditorOption.wordSegmenterLocales), position),
		getSelection: () => viewModel.getSelection(),
		getOption: (option: EditorOption) => configuration.options.get(option),
		_getViewModel: () => viewModel,
		pushUndoStop,
		executeCommands: (source: string, commands: ICommand[]) => {
			if (source === 'editor.action.transpose') {
				// The first commands are not those of the first cursors if one of them has a selection, which gets lost.
				const rest = commands.slice();
				commands = viewModel.getSelections().map(selection => {
					const isAtEnd = selection.getPosition().equals(model.getFullModelRange().getEndPosition());
					return selection.isEmpty() && !isAtEnd ? rest.shift()! : null;
				}) as ICommand[];
			}
			if (source.startsWith('editor.action.sortLines')) {
				const blocks = blocksToSort(viewModel.getSelections(), model, source.endsWith('Descending'));
				commands = viewModel.getSelections().map((_, i) => commands[blocks.findIndex(block => block.member === i)] ?? null) as ICommand[];
			}
			viewModel.executeCommands(commands, source);
		},
		executeEdits: (source: string, edits: ISingleEditOperation[], cursors?: Selection[]) => {
			if (cursors && source.startsWith('deleteAll')) {
				const ranges = edits.map(edit => Range.lift(edit.range));
				const primary = viewModel.getSelection();
				const isPrimary = (range: Range) => range.intersectRanges(primary) !== null;
				cursors = [...ranges.filter(isPrimary).slice(-1), ...ranges.filter(range => !isPrimary(range))].map(range => Selection.fromPositions(moveWithDeleted(range.getStartPosition(), ranges.filter(other => other !== range))));
			}
			if (cursors && source === 'editor.action.removeDuplicateLines') {
				const blocks = blocksOf(viewModel.getSelections(), false);
				cursors = viewModel.getSelections().map((_, i) => cursors![blocks.findIndex(block => block.members.includes(i))]);
			}
			if (cursors && source === 'editor.action.joinLines') {
				// So is a start in it.
				cursors = cursors.map(cursor => cursor.getDirection() === SelectionDirection.RTL ? Selection.fromPositions(cursor.getPosition()) : cursor);
			}
			if (cursors && source === 'editor.action.reverseLines') {
				const blocks = blocksOf(viewModel.getSelections(), true);
				cursors = viewModel.getSelections().map((selection, i) => {
					const { startLineNumber: start, endLineNumber: end } = edits[blocks.findIndex(block => block.members.includes(i))].range;
					const moved = (line: number) => line <= end ? end - line + start : line;
					return new Selection(moved(selection.selectionStartLineNumber), selection.selectionStartColumn, moved(selection.positionLineNumber), selection.positionColumn);
				});
			}
			viewModel.executeEdits(source, edits, () => cursors ?? null, EditSources.unknown({ name: source }));
		},
		revealAllCursors: (horizontally: boolean) => viewModel.revealAllCursors('api', horizontally),
	} as unknown as ICodeEditor;
	const accessor = {
		get: (id: unknown) => id === IConfigurationService ? { getValue: () => trimsStrings } : id === ILanguageConfigurationService ? service : undefined,
	} as unknown as ServicesAccessor;
	return (id, args) => {
		// The precondition of each of them.
		if (!isReadOnly) {
			running = id;
			try {
				actions.get(id)!.run(accessor, editor, args ?? {});
			} finally {
				running = '';
			}
		}
	};
}

/** Runs the commands of `linesOperations.ts` one after the other in a view model. */
export function linesOperations(input: Input): unknown {
	const service = createTwoLanguages(input.languages.map(index => indentationLanguages[index]));
	const registration = TokenizationRegistry.register(twoLanguageNames[0], twoLanguagesTokenizer) ?? Disposable.None;
	const unexpectedErrorHandler = errorHandler.getUnexpectedErrorHandler();
	const { tabSize, indentSize, insertSpaces } = input;
	const model = createModel(input.lines.join(input.eol), service, { tabSize, indentSize, insertSpaces, languages: twoLanguageNames });
	const { configuration, viewModel } = createViewModel(model, input.options, service);
	const execute = createLinesEditor(model, configuration, viewModel, service, input.trimsStrings);
	const isReadOnly = configuration.options.get(EditorOption.readOnly);

	const errors: string[] = [];
	errorHandler.setUnexpectedErrorHandler(error => errors.push('unexpected'));
	try {
		model.tokenization.forceTokenization(1 + input.tokenized % model.getLineCount());
		const results: unknown[] = [];
		for (const [kind, argument] of input.steps) {
			let failed = false;
			try {
				switch (kind) {
					case 'select': viewModel.setSelections('api', (argument as number[][]).map(([line, column, endLine, endColumn]) => {
						const at = (line: number, column: number) => {
							const lineNumber = 1 + line % model.getLineCount();
							return { lineNumber, column: 1 + column % model.getLineMaxColumn(lineNumber) };
						};
						return Selection.fromPositions(model.validatePosition(at(line, column)) as any, model.validatePosition(at(line + endLine, endColumn)) as any);
					}), CursorChangeReason.NotSet); break;
					case 'type': viewModel.type(argument, 'keyboard'); break;
					case 'undo': if (!isReadOnly) { model.undo(); } break;
					case 'redo': if (!isReadOnly) { model.redo(); } break;
					case 'editor.action.transpose':
						// Upstream breaks a character of two units, such as the lower case of İ, and a line break of two into two of them.
						if (viewModel.getSelections().some(({ positionLineNumber: line }) => /[\ud800-\udfff\u0300-\u036f]/.test(model.getLineContent(line)) || model.getEOL() !== '\n')) { break; }
					// falls through
					default:
						execute(kind, argument);
				}
			} catch {
				// Edits that overlap, as those of selections that do
				failed = true;
			}
			results.push([failed, model.getValue(), viewModel.getSelections().map(describeSelection)]);
		}
		return [results, errors];
	} finally {
		viewModel.dispose();
		model.dispose();
		errorHandler.setUnexpectedErrorHandler(unexpectedErrorHandler);
		registration.dispose();
	}
}
