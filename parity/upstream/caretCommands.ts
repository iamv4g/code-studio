import './browserStandIns.js';
import { nextCharLength, prevCharLength } from '../../upstream/src/vs/base/common/strings.js';
import { ICodeEditor } from '../../upstream/src/vs/editor/browser/editorBrowser.js';
import { EditorExtensionsRegistry } from '../../upstream/src/vs/editor/browser/editorExtensions.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { EditOperation, ISingleEditOperation } from '../../upstream/src/vs/editor/common/core/editOperation.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { MoveOperations } from '../../upstream/src/vs/editor/common/cursor/cursorMoveOperations.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { ICommand, IEditOperationBuilder } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { ILanguageConfigurationService } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { EditSources } from '../../upstream/src/vs/editor/common/textModelEditSource.js';
import { ViewModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelImpl.js';
import '../../upstream/src/vs/editor/contrib/caretOperations/browser/caretOperations.js';
import { MoveCaretCommand } from '../../upstream/src/vs/editor/contrib/caretOperations/browser/moveCaretCommand.js';
import '../../upstream/src/vs/editor/contrib/caretOperations/browser/transpose.js';
import '../../upstream/src/vs/editor/contrib/insertFinalNewLine/browser/insertFinalNewLine.js';
import '../../upstream/src/vs/editor/contrib/lineSelection/browser/lineSelection.js';
import '../../upstream/src/vs/editor/contrib/wordPartOperations/browser/wordPartOperations.js';
import { ServicesAccessor } from '../../upstream/src/vs/platform/instantiation/common/instantiation.js';
import { describeSelection } from './cursors.js';
import { createModel, createViewModel } from './cursorSetup.js';
import { createTwoLanguages, twoLanguageNames } from './indentation.js';

interface Input {
	lines: string[];
	eol: string;
	options: Record<string, unknown>;
	steps: [string, any][];
}

const actions = new Map([...EditorExtensionsRegistry.getEditorActions()].map(action => [action.id, action]));
const writable = new Set(['deleteWordPartLeft', 'deleteWordPartRight', 'editor.action.moveCarretLeftAction', 'editor.action.moveCarretRightAction', 'editor.action.transposeLetters', 'editor.action.insertFinalNewLine']);

// What VS Code gets wrong with these actions, and what the port does; port/notes/cursor.md has the cases, "Carets".

/** Whether two selections move as one: those in one line also if they only touch. */
const belongTogether = (a: Selection, b: Selection) => a.isSingleLine() && b.isSingleLine()
	? a.startLineNumber === b.startLineNumber && a.startColumn <= b.endColumn && b.startColumn <= a.endColumn
	: a.getStartPosition().isBefore(b.getEndPosition()) && b.getStartPosition().isBefore(a.getEndPosition());

/**
 * What to move, where upstream takes half of a character or text of another selection. Undefined if it does neither.
 *
 * It writes the lines anew, from the last block to the first, to compare them with what the edits make.
 */
function moveCorrected(model: TextModel, selections: Selection[], left: boolean): { lines: Map<number, string>; edits: ISingleEditOperation[]; selections: Selection[] } | undefined {
	const canMove = (selection: Selection) => !selection.isEmpty() && selection.isSingleLine();
	// The number of the block of each selection: that of the first one that it can be reached from.
	const blocks = selections.map((_, i) => i);
	for (let changed = true; changed;) {
		changed = false;
		selections.forEach((a, i) => selections.forEach((b, j) => {
			if (blocks[i] < blocks[j] && belongTogether(a, b)) {
				blocks[j] = blocks[i];
				changed = true;
			}
		}));
	}
	let isCorrected = selections.some((a, i) => selections.some((b, j) => i !== j && blocks[i] === blocks[j] && (canMove(a) || canMove(b))));
	const result = [...selections];
	const lines = new Map<number, string>();
	const edits: ISingleEditOperation[] = [];
	const members = [...new Set(blocks)].map(block => selections.map((_, i) => i).filter(i => blocks[i] === block));
	const startOf = (indexes: number[]) => Math.min(...indexes.map(i => selections[i].startColumn));
	members.sort((a, b) => startOf(b) - startOf(a));
	for (const indexes of members) {
		const all = indexes.map(i => selections[i]);
		const start = startOf(indexes) - 1;
		const end = Math.max(...all.map(selection => selection.endColumn)) - 1;
		if (start === end || all.some(selection => !selection.isSingleLine())) {
			continue;
		}
		const lineNumber = all[0].startLineNumber;
		const original = model.getLineContent(lineNumber);
		// Behind the block nothing of the line has changed that this one needs, but its length is the same.
		const line = lines.get(lineNumber) ?? original;
		// Not into another selection that is within the same character.
		const isFree = (at: number) => !selections.some((other, i) => !indexes.includes(i) && other.startLineNumber <= lineNumber && other.endLineNumber >= lineNumber
			&& (other.startLineNumber < lineNumber || other.startColumn - 1 <= at) && (other.endLineNumber > lineNumber || other.endColumn - 1 > at));
		const most = left ? (start > 0 ? prevCharLength(original, start) : 0) : (end < original.length ? nextCharLength(original, end) : 0);
		let length = 0;
		while (length < most && isFree(left ? start - 1 - length : end + length) && !selections.some((other, i) => !indexes.includes(i) && length > 0 && (left ? other.endLineNumber === lineNumber && other.endColumn - 1 === start - length : other.startLineNumber === lineNumber && other.startColumn - 1 === end + length))) {
			length++;
		}
		// Upstream takes one unit of the character, also out of a selection of several lines beside this one.
		isCorrected ||= most > 0 && length !== 1;
		if (length === 0) {
			continue;
		}
		const text = line.slice(start, end);
		lines.set(lineNumber, left
			? line.slice(0, start - length) + text + original.slice(start - length, start) + line.slice(end)
			: line.slice(0, start) + original.slice(end, end + length) + text + line.slice(end + length));
		const from = left ? start - length : end;
		const to = left ? end : start;
		edits.push(EditOperation.delete(new Range(lineNumber, from + 1, lineNumber, from + length + 1)));
		edits.push(EditOperation.replace(new Range(lineNumber, to + 1, lineNumber, to + 1), original.slice(from, from + length)));
		const by = left ? -length : length;
		for (const i of indexes) {
			result[i] = new Selection(lineNumber, selections[i].startColumn + by, lineNumber, selections[i].endColumn + by);
		}
	}
	return isCorrected ? { lines, edits, selections: result } : undefined;
}

/** Runs an action or a command by its id in an editor that has only what they ask for. The benchmark takes it without the corrections. */
export function createCaretEditor(model: TextModel, configuration: IEditorConfiguration, viewModel: ViewModel, service: ILanguageConfigurationService, corrects = true): (id: string) => void {
	const isReadOnly = configuration.options.get(EditorOption.readOnly);
	const editor = {
		hasModel: () => true,
		getModel: () => model,
		_getViewModel: () => viewModel,
		getSelections: () => viewModel.getSelections(),
		getSelection: () => viewModel.getSelection(),
		getOption: (option: EditorOption) => configuration.options.get(option),
		revealPosition: () => { },
		pushUndoStop: () => { if (!isReadOnly) { model.pushStackElement(); } },
		executeCommands: (source: string, commands: ICommand[]) => viewModel.executeCommands(commands, source),
	} as unknown as ICodeEditor;
	const accessor = { get: () => service } as unknown as ServicesAccessor;
	return id => {
		if (isReadOnly && writable.has(id)) {
			return; // The precondition of each of them.
		}
		if (corrects) {
			if (id === 'editor.action.moveCarretLeftAction' || id === 'editor.action.moveCarretRightAction') {
				const left = id === 'editor.action.moveCarretLeftAction';
				const selections = viewModel.getSelections();
				const corrected = moveCorrected(model, selections, left);
				const edits = corrected?.edits ?? [];
				let after = corrected?.selections;
				if (!corrected) {
					// The edits of upstream's own commands. Made as edits, because a place where two cursors meet for a moment can change
					// which one counts as the last one, and so the direction of a selection when cursors meet later.
					after = selections.map(selection => {
						const command = new MoveCaretCommand(selection, left);
						const count = edits.length;
						command.getEditOperations(model, { addEditOperation: (range: Range, text: string | null) => { edits.push({ range, text }); } } as unknown as IEditOperationBuilder);
						return edits.length > count ? command.computeCursorState(model, null!) : selection;
					});
				}
				editor.pushUndoStop();
				if (edits.length > 0) {
					viewModel.executeEdits(id, edits, () => after!, EditSources.unknown({ name: id }));
				}
				for (const [line, text] of corrected?.lines ?? []) {
					if (model.getLineContent(line) !== text) {
						throw new Error(`Line ${line} is not ${text}`);
					}
				}
				editor.pushUndoStop();
				return;
			}
			if (id === 'editor.action.transposeLetters') {
				// Upstream gives a command to the wrong cursor when one before it has none. So each cursor is asked alone.
				const commands = viewModel.getSelections().map(selection => {
					let command: ICommand | null = null;
					actions.get(id)!.run(accessor, { ...editor, getSelections: () => [selection], pushUndoStop: () => { }, executeCommands: (_: string, commands: ICommand[]) => { command = commands[0]; } } as unknown as ICodeEditor, {});
					// The first character of the text has none before it. Upstream sees that only if it has one unit, and else replaces it by itself.
					const { lineNumber, column } = selection.getPosition();
					const end = column === model.getLineMaxColumn(lineNumber) ? selection.getPosition() : MoveOperations.rightPosition(model, lineNumber, column);
					const middle = MoveOperations.leftPosition(model, end);
					const isAlone = MoveOperations.leftPosition(model, middle).equals(middle);
					return isAlone ? null : command;
				});
				if (commands.some(command => command !== null)) {
					editor.pushUndoStop();
					viewModel.executeCommands(commands as ICommand[], id);
					editor.pushUndoStop();
				}
				return;
			}
			if (id === 'editor.action.insertFinalNewLine' && /^[ \t]*$/.test(model.getLineContent(model.getLineCount()))) {
				return; // Upstream adds a line.
			}
		}
		const action = actions.get(id);
		if (action) {
			action.run(accessor, editor, {});
		} else {
			(EditorExtensionsRegistry.getEditorCommand(id) as unknown as { runEditorCommand(accessor: ServicesAccessor, editor: ICodeEditor, args: unknown): void }).runEditorCommand(accessor, editor, null);
		}
	};
}

/** Runs the commands one after the other in a view model. */
export function caretCommands(input: Input): unknown {
	const service = createTwoLanguages([{}, {}]);
	const model = createModel(input.lines.join(input.eol), service, { languages: twoLanguageNames });
	const { configuration, viewModel } = createViewModel(model, input.options, service);
	viewModel.setHasFocus(true); // Undo brings the cursors back only with it.
	const execute = createCaretEditor(model, configuration, viewModel, service);
	const isReadOnly = configuration.options.get(EditorOption.readOnly);
	try {
		return input.steps.map(([kind, argument]) => {
			let failed = false;
			try {
				switch (kind) {
					case 'select': viewModel.setSelections('api', (argument as number[][]).map(([line, column, endLine, endColumn]) => {
						const at = (line: number, column: number) => {
							const lineNumber = 1 + line % model.getLineCount();
							return model.validatePosition(new Position(lineNumber, 1 + column % model.getLineMaxColumn(lineNumber)));
						};
						return Selection.fromPositions(at(line, column), at(line + endLine, endColumn));
					}), CursorChangeReason.NotSet); break;
					case 'type': viewModel.type(argument, 'keyboard'); break;
					case 'undo': if (!isReadOnly) { model.undo(); } break;
					case 'redo': if (!isReadOnly) { model.redo(); } break;
					default: execute(kind);
				}
			} catch {
				failed = true;
			}
			return [failed, model.getValue(), viewModel.getSelections().map(describeSelection)];
		});
	} finally {
		viewModel.dispose();
		model.dispose();
	}
}
