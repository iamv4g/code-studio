import './browserStandIns.js';
import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { Disposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { ICodeEditor } from '../../upstream/src/vs/editor/browser/editorBrowser.js';
import { EditorExtensionsRegistry } from '../../upstream/src/vs/editor/browser/editorExtensions.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { EditorOption, IComputedEditorOptions } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { EditOperation, ISingleEditOperation } from '../../upstream/src/vs/editor/common/core/editOperation.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection, SelectionDirection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { ICommand, IEditOperationBuilder } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { StandardTokenType } from '../../upstream/src/vs/editor/common/encodedTokenAttributes.js';
import { TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { CommentRule } from '../../upstream/src/vs/editor/common/languages/languageConfiguration.js';
import { ILanguageConfigurationService } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { EndOfLinePreference, ITextModel, TrackedRangeStickiness } from '../../upstream/src/vs/editor/common/model.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { EditSources } from '../../upstream/src/vs/editor/common/textModelEditSource.js';
import { ViewModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelImpl.js';
import { BlockCommentCommand } from '../../upstream/src/vs/editor/contrib/comment/browser/blockCommentCommand.js';
import '../../upstream/src/vs/editor/contrib/comment/browser/comment.js';
import { LineCommentCommand, Type } from '../../upstream/src/vs/editor/contrib/comment/browser/lineCommentCommand.js';
import { ServicesAccessor } from '../../upstream/src/vs/platform/instantiation/common/instantiation.js';
import { describeSelection } from './cursors.js';
import { createModel, createViewModel } from './cursorSetup.js';
import { createTwoLanguages, twoLanguageNames, twoLanguagesTokenizer } from './indentation.js';

interface Input {
	lines: string[];
	languages: [number, number];
	tabSize: number;
	indentSize: number;
	options: Record<string, unknown>;
	tokenized: number;
	steps: [string, any][];
}

/** What the languages have. `comments.dart` has the same. */
export const commentRules: (CommentRule | undefined)[] = [
	{ lineComment: '//', blockComment: ['/*', '*/'] },
	{ blockComment: ['/*', '*/'] },
	{ blockComment: ['<!--', '-->'] },
	{ lineComment: '#', blockComment: ['"""', '"""'] },
	{ lineComment: { comment: '@Rem ', noIndent: true } },
	{ lineComment: { comment: '//', noIndent: true }, blockComment: ['{/*', '*/}'] },
	{ lineComment: 'rem' },
	{},
	undefined,
	{ lineComment: ';', blockComment: [';', ' '] },
];

// What VS Code gets wrong with these actions, and what the port does; port/notes/cursor.md has the cases, "Comments".

/** Whether that is done here too. The benchmark measures upstream as it is. */
let isCorrected = false;

// A comment with a single space, or with an end token that begins with one directly behind the start token: upstream counts the
// space twice, and takes away a character on each side of the comment.
const prototype = BlockCommentCommand.prototype as unknown as { _usedEndToken: string | null; _createOperationsForBlockComment(selection: Range, startToken: string, endToken: string, insertSpace: boolean, model: ITextModel, builder: IEditOperationBuilder): void };
const createOperations = prototype._createOperationsForBlockComment;
const createRemoveOperations = BlockCommentCommand._createRemoveBlockCommentOperations;
let running: ITextModel | null = null;
prototype._createOperationsForBlockComment = function (selection, startToken, endToken, insertSpace, model, builder) {
	// Two tokens in one, such as `/*\/`, which upstream takes for a comment.
	if (isCorrected && selection.isSingleLine()) {
		const text = model.getLineContent(selection.startLineNumber);
		const innerStart = text.lastIndexOf(startToken, selection.startColumn - 1 + startToken.length) + startToken.length;
		const end = text.indexOf(endToken, selection.endColumn - 1 - endToken.length);
		if (innerStart >= startToken.length && end !== -1 && end < innerStart && innerStart < end + endToken.length) {
			const edits = BlockCommentCommand._createAddBlockCommentOperations(selection, startToken, endToken, insertSpace);
			this._usedEndToken = edits.length === 1 ? endToken : null;
			edits.forEach(edit => builder.addTrackedEditOperation(edit.range, edit.text));
			return;
		}
	}
	running = model;
	try {
		createOperations.call(this, selection, startToken, endToken, insertSpace, model, builder);
	} finally {
		running = null;
	}
};
BlockCommentCommand._createRemoveBlockCommentOperations = (range: Range, startToken: string, endToken: string): ISingleEditOperation[] => {
	if (isCorrected && running && startToken.endsWith(' ') && endToken.startsWith(' ')) {
		// Then the two places are the wrong way round, and the range begins at the end token with its space.
		const { startLineNumber: line, startColumn, endColumn } = range;
		const start = startToken.slice(0, -1);
		if (range.isSingleLine() && endColumn === startColumn + 1 && startColumn > start.length) {
			const all = new Range(line, startColumn - start.length, line, startColumn + endToken.length);
			if (running.getValueInRange(all) === start + endToken) {
				return [EditOperation.delete(all)];
			}
		}
	}
	return createRemoveOperations(range, startToken, endToken);
};

/** The tokens in `text` without a partner there. */
function looseTokens(text: string, startToken: string, endToken: string): { starts: number; ends: number } {
	let starts = 0, ends = 0;
	for (let i = 0; i < text.length;) {
		if (text.startsWith(endToken, i)) {
			if (starts > 0) { starts--; } else { ends++; }
			i += endToken.length;
		} else if (text.startsWith(startToken, i)) {
			starts++;
			i += startToken.length;
		} else {
			i++;
		}
	}
	return { starts, ends };
}

// Two tokens that belong to different comments, or that share a character: upstream takes both away, which breaks the comments.
// And in a language without line comments its commands to add and to remove toggle too.
interface LineCommand { _type: Type; _ignoreEmptyLines: boolean; _attemptRemoveBlockComment(model: ITextModel, s: Selection, startToken: string, endToken: string): ISingleEditOperation[] | null }
const linePrototype = LineCommentCommand.prototype as unknown as LineCommand;
const attemptRemove = linePrototype._attemptRemoveBlockComment;
linePrototype._attemptRemoveBlockComment = function (model, s, startToken, endToken) {
	const remove = (seen: ITextModel, selection: Selection) => {
		running = seen;
		try {
			return attemptRemove.call(this, seen, selection, startToken, endToken);
		} finally {
			running = null;
		}
	};
	if (!isCorrected) {
		return remove(model, s);
	}
	const removeOnly = (comment: Range) => remove(onlyComment(model, comment.getStartPosition(), comment.getEndPosition(), startToken, endToken), Selection.fromRange(comment, SelectionDirection.LTR))!;
	if (this._type !== Type.Toggle) {
		const comments = ownLineComments(model, s.startLineNumber, s.endLineNumber, startToken, endToken);
		if (this._type === Type.ForceRemove) {
			return comments.flatMap(removeOnly);
		}
		const withText = Array.from({ length: s.endLineNumber - s.startLineNumber + 1 }, (_, i) => s.startLineNumber + i)
			.filter(line => model.getLineContent(line).trim() !== '');
		const isInComment = (line: number) => comments.some(comment => comment.startLineNumber <= line && line <= comment.endLineNumber)
			|| hasOnlyCommentTokens(model, line);
		return withText.length > 0 ? withText.every(isInComment) ? [] : null : this._ignoreEmptyLines ? [] : null;
	}
	const startLine = model.getLineContent(s.startLineNumber), endLine = model.getLineContent(s.endLineNumber);
	const all = commentAround(model, s.startLineNumber, s.endLineNumber, startToken, endToken);
	const start = startLine.lastIndexOf(startToken, endToken.length + Math.max(model.getLineFirstNonWhitespaceColumn(s.startLineNumber), s.startColumn) - 1);
	const end = endLine.indexOf(endToken, s.endColumn - 1 - startToken.length);
	const removeFirst = () => {
		const start = s.isEmpty() ? startLine.indexOf(startToken) : -1;
		const end = start === -1 ? -1 : startLine.indexOf(endToken, start + startToken.length);
		return end === -1 ? null : removeOnly(new Range(s.startLineNumber, start + 1, s.startLineNumber, end + 1));
	};
	if (start !== -1 && end !== -1) {
		// A range turns its two ends around if they are the wrong way.
		if ((!s.isSingleLine() || start < end) && isOfOne(model, new Range(s.startLineNumber, start + 1, s.endLineNumber, end + 1), startToken, endToken)) {
			return remove(model, s);
		}
		// Those around all of it, which upstream finds only if there are no others inside.
		return all ? removeOnly(all) : removeFirst();
	}
	if (end !== -1 && endLine.lastIndexOf(startToken, end) + startToken.length > end) {
		const before = end < startToken.length ? -1 : endLine.lastIndexOf(startToken, end - startToken.length);
		return before === -1 ? removeFirst() : removeOnly(new Range(s.endLineNumber, before + 1, s.endLineNumber, end + 1));
	}
	return remove(model, s);
};

function hasOnlyCommentTokens(model: ITextModel, line: number): boolean {
	if (!model.tokenization.hasAccurateTokensForLine(line)) {
		return false;
	}
	const text = model.getLineContent(line), tokens = model.tokenization.getLineTokens(line);
	return [...text].length > 0 && Array.from({ length: text.length }, (_, i) => i)
		.every(i => /\s/.test(text[i]) || tokens.getStandardTokenType(tokens.findTokenIndexAtOffset(i)) === StandardTokenType.Comment);
}

/** The outermost comments in some lines with only spaces and other comments beside them, from one token to the other. */
function ownLineComments(model: ITextModel, first: number, last: number, startToken: string, endToken: string): Range[] {
	const text = model.getValueInRange(new Range(first, 1, last, model.getLineMaxColumn(last)), EndOfLinePreference.LF);
	/** Where the comment that begins at `start` ends if others can be inside, or -1. */
	const endOf = (start: number) => {
		for (let i = start + startToken.length, depth = 1; i < text.length;) {
			if (text.startsWith(endToken, i)) {
				if (--depth === 0) { return i; }
				i += endToken.length;
			} else if (text.startsWith(startToken, i)) {
				depth++;
				i += startToken.length;
			} else {
				i++;
			}
		}
		return -1;
	};
	const comments: [number, number][] = [];
	/** From the first comment without an end on, each goes to the first end token, as in CSS. */
	let isFlat = false;
	let live = '';
	for (let i = 0; i < text.length;) {
		const isStart = text.startsWith(startToken, i);
		let end = isStart && !isFlat ? endOf(i) : -1;
		if (isStart && end === -1) {
			isFlat = true;
			end = text.indexOf(endToken, i + startToken.length);
		}
		if (end !== -1) {
			comments.push([i, end]);
			live += text.substring(i, end).replace(/[^\n]/g, ' ') + ' '.repeat(endToken.length);
			i = end + endToken.length;
		} else {
			live += text[i++];
		}
	}
	const lines = live.split('\n');
	const at = (offset: number) => {
		const before = text.substring(0, offset).split('\n');
		return new Position(first + before.length - 1, before.at(-1)!.length + 1);
	};
	return comments.map(([start, end]) => Range.fromPositions(at(start), at(end)))
		.filter(comment => [comment.startLineNumber, comment.endLineNumber].every(line => lines[line - first].trim() === ''));
}

/** Whether the tokens at the two ends of `comment` belong together, with nothing but whole comments beside them in their lines. */
function isOfOne(model: ITextModel, comment: Range, startToken: string, endToken: string): boolean {
	const innerStart = comment.startColumn - 1 + startToken.length, innerEnd = comment.endColumn - 1;
	const startLine = model.getLineContent(comment.startLineNumber);
	return comment.isSingleLine()
		? innerStart <= innerEnd && looseTokens(startLine.substring(innerStart, innerEnd), startToken, endToken).ends === 0
		: looseTokens(startLine.substring(innerStart), startToken, endToken).ends === 0
			&& looseTokens(model.getLineContent(comment.endLineNumber).substring(0, innerEnd), startToken, endToken).starts === 0;
}

/** From one token to the other, if all text of the lines is in one comment. */
function commentAround(model: ITextModel, first: number, last: number, startToken: string, endToken: string): Range | null {
	const start = model.getLineContent(first), end = model.getLineContent(last).trimEnd();
	if (!start.trimStart().startsWith(startToken) || !end.endsWith(endToken)) {
		return null;
	}
	const comment = new Range(first, start.length - start.trimStart().length + 1, last, end.length - endToken.length + 1);
	return comment.startColumn === start.length - start.trimStart().length + 1 && isOfOne(model, comment, startToken, endToken) ? comment : null;
}

/** The text with nothing in the lines of `start` and `end` but the two tokens there, and the spaces between them. */
function onlyComment(model: ITextModel, start: Position, end: Position, startToken: string, endToken: string): ITextModel {
	const getLineContent = (line: number) => {
		const text = model.getLineContent(line);
		if (line !== start.lineNumber && line !== end.lineNumber) {
			return text;
		}
		const from = line === start.lineNumber ? start.column - 1 : -startToken.length;
		const to = line === end.lineNumber ? end.column - 1 : text.length;
		return ' '.repeat(Math.max(from, 0)) + (from < 0 ? '' : startToken) + text.substring(from + startToken.length, to).replace(/[^ ]/g, '_')
			+ (line === end.lineNumber ? endToken + ' '.repeat(text.length - to - endToken.length) : '');
	};
	return {
		getLineContent,
		getLineFirstNonWhitespaceColumn: (line: number) => model.getLineFirstNonWhitespaceColumn(line),
		getValueInRange: (range: Range) => getLineContent(range.startLineNumber).substring(range.startColumn - 1, range.endColumn - 1),
	} as unknown as ITextModel;
}

// To remove comments where empty lines count and the tokens stand in the first column: upstream removes as many spaces from a
// line that has only spaces as the token is long.
const analyzeLines = LineCommentCommand._analyzeLines;
LineCommentCommand._analyzeLines = (...parameters) => {
	const result = analyzeLines(...parameters);
	if (isCorrected && result.supported && result.shouldRemoveComments) {
		const [, , model, , startLineNumber] = parameters;
		result.lines.forEach((line, i) => line.ignore ||= model.getLineContent(startLineNumber + i).trim() === '');
	}
	return result;
};

/** A selection without a last line of which it has nothing. */
function linesOf(selection: Selection, model: ITextModel): Selection {
	const end = selection.endLineNumber - 1;
	return selection.isSingleLine() || selection.endColumn > 1 ? selection : selection.setEndPosition(end, model.getLineMaxColumn(end));
}

const types: Record<string, Type> = {
	'editor.action.commentLine': Type.Toggle,
	'editor.action.addCommentLine': Type.ForceAdd,
	'editor.action.removeCommentLine': Type.ForceRemove,
};

type Edit = { range: Range; text: string | null; tokens: { line: string | null; blockStart: string | null } };

/** The edits of upstream for `lines`, which it does not cut once more. */
function editsFor(lines: Selection, model: TextModel, options: IComputedEditorOptions, service: ILanguageConfigurationService, type: Type): Edit[] {
	const { insertSpace, ignoreEmptyLines } = options.get(EditorOption.comments);
	const selection = lines.isSingleLine() || lines.endColumn > 1 ? lines : lines.setEndPosition(lines.endLineNumber + 1, 1);
	const edits: Omit<Edit, 'tokens'>[] = [];
	new LineCommentCommand(service, selection, model.getOptions().indentSize, type, insertSpace, ignoreEmptyLines).getEditOperations(model, {
		addEditOperation: (range: Range, text: string | null) => edits.push({ range: Range.lift(range), text }),
		addTrackedEditOperation: undefined!,
		trackSelection: () => '',
	});
	const comments = service.getLanguageConfiguration(model.getLanguageIdAtPosition(lines.startLineNumber, 1)).comments;
	return edits.map(edit => ({ ...edit, tokens: { line: comments?.lineCommentToken || null, blockStart: comments?.blockCommentStartToken || null } }));
}

/** The lines of the selections, each only once: the selection that comes first in `ranked` has it. */
function apart(ranked: { lines: Selection; rank: number }[], model: TextModel): Selection[] {
	const owners = new Map<number, Selection>();
	for (const { lines } of [...ranked].sort((a, b) => a.rank - b.rank)) {
		for (let line = lines.startLineNumber; line <= lines.endLineNumber; line++) {
			if (!owners.has(line)) { owners.set(line, lines); }
		}
	}
	const result: Selection[] = [];
	const numbers = [...owners.keys()].sort((a, b) => a - b);
	for (let i = 0; i < numbers.length; i++) {
		const first = i, owner = owners.get(numbers[i])!;
		while (numbers[i + 1] === numbers[i] + 1 && owners.get(numbers[i + 1]) === owner) { i++; }
		result.push(Selection.fromPositions(
			numbers[first] === owner.startLineNumber ? owner.getStartPosition() : new Position(numbers[first], 1),
			numbers[i] === owner.endLineNumber ? owner.getEndPosition() : new Position(numbers[i], model.getLineMaxColumn(numbers[i])),
		));
	}
	return result;
}

/**
 * Runs upstream's command for each line only once, and puts the cursors where their text is. Returns false for selections with
 * which upstream does both itself, so that its own action can run.
 */
function changeLinesOnce(id: string, model: TextModel, configuration: IEditorConfiguration, viewModel: ViewModel, service: ILanguageConfigurationService): boolean {
	const type = types[id];
	const sorted = viewModel.getSelections().map((selection, rank) => ({ selection, rank, lines: linesOf(selection, model) }));
	sorted.sort((a, b) => Range.compareRangesUsingStarts(a.selection, b.selection));
	const parts = apart(sorted, model);
	const edits = parts.map(lines => editsFor(lines, model, configuration.options, service, type));
	const all = edits.flat();
	const editIn = (line: number) => all.find(edit => edit.range.startLineNumber === line);
	/** Whether the edits remove all that there is of `lines`. */
	const losesAll = (lines: Selection) => lines.isSingleLine() && Array.from({ length: lines.endColumn - lines.startColumn }, (_, i) => lines.startColumn + i)
		.every(column => all.some(({ range }) => range.startLineNumber === lines.startLineNumber && range.startColumn <= column && column < range.endColumn));
	const isBlank = (line: number) => model.getLineFirstNonWhitespaceColumn(line) === 0;
	const isRight =
		// No line has two of them, also not as the last one, of which a selection has nothing.
		sorted.every(({ selection }, i) => i === 0 || sorted[i - 1].selection.endLineNumber < selection.startLineNumber)
		// None has nothing to do beside others, so that its cursor stays in its old column.
		&& (all.length === 0 || edits.every(edits => edits.length > 0))
		// None ends in a line without text, where upstream moves the other end too, or is a cursor before an empty comment.
		&& sorted.every(({ selection, lines }) => !isBlank(selection.positionLineNumber) && !isBlank(lines.endLineNumber)
			|| selection.isEmpty() && selection.positionColumn === model.getLineMaxColumn(selection.positionLineNumber))
		// None goes up and has only a line break afterwards, which upstream turns around.
		&& sorted.every(({ selection, lines }) => lines === selection || selection.getDirection() === SelectionDirection.LTR || !losesAll(lines));
	if (isRight) {
		return false;
	}
	if (all.length === 0) {
		return true;
	}
	const tracked = sorted.map(({ selection, lines }) => {
		const isAtEnd = lines.startColumn === model.getLineMaxColumn(lines.startLineNumber);
		const range = model._setTrackedRange(null, lines, !lines.isEmpty() ? TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges
			: isAtEnd ? TrackedRangeStickiness.GrowsOnlyWhenTypingBefore : TrackedRangeStickiness.GrowsOnlyWhenTypingAfter);
		// What is added at the end of a line without text
		const edit = isBlank(selection.positionLineNumber) || isBlank(lines.endLineNumber) ? editIn(lines.endLineNumber) : undefined;
		const added = edit && edit.range.isEmpty() && edit.range.startColumn === model.getLineMaxColumn(lines.endLineNumber) ? edit : undefined;
		return { selection, lines, range, isAtEnd, added };
	});
	viewModel.executeEdits(id, all.map(({ range, text }) => ({ range, text })), () => tracked.map(({ selection, lines, range, isAtEnd, added }) => {
		const { startLineNumber, startColumn, endLineNumber, endColumn } = model._getTrackedRange(range)!;
		let [start, end] = [startColumn, endColumn];
		if (added && lines.isEmpty()) {
			if (!added.tokens.line && added.text!.length > added.tokens.blockStart!.length + 1) {
				start = end = added.range.startColumn + added.tokens.blockStart!.length + 1;
			} else if (added.tokens.line && isAtEnd) {
				start = end = start + added.text!.length;
			}
		} else if (added && added.tokens.line && lines === selection && lines.getDirection() === SelectionDirection.LTR && lines.endColumn === added.range.startColumn) {
			end += added.text!.length;
		}
		const last = lines === selection ? new Position(endLineNumber, end) : selection.getEndPosition();
		return Selection.fromRange(Range.fromPositions(new Position(startLineNumber, start), last), selection.getDirection());
	}), EditSources.unknown({ name: id }));
	for (const { range } of tracked) {
		model._setTrackedRange(range, null!, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges);
	}
	return true;
}

const actions = new Map([...EditorExtensionsRegistry.getEditorActions()].map(action => [action.id, action]));

/** Runs an action by its id in an editor that has only what the actions ask for. The benchmark uses it too. */
export function createCommentsEditor(model: TextModel, configuration: IEditorConfiguration, viewModel: ViewModel, service: ILanguageConfigurationService): (id: string) => void {
	const isReadOnly = configuration.options.get(EditorOption.readOnly);
	const editor = {
		hasModel: () => true,
		getModel: () => model,
		getSelections: () => viewModel.getSelections(),
		getOption: (option: EditorOption) => configuration.options.get(option),
		pushUndoStop: () => model.pushStackElement(),
		executeCommands: (source: string, commands: ICommand[]) => viewModel.executeCommands(commands, source),
	} as unknown as ICodeEditor;
	const accessor = { get: () => service } as unknown as ServicesAccessor;
	return id => {
		// The precondition of each of them.
		if (!isReadOnly) {
			if (!isCorrected || !(id in types)) {
				actions.get(id)!.run(accessor, editor, {});
				return;
			}
			editor.pushUndoStop();
			if (!changeLinesOnce(id, model, configuration, viewModel, service)) {
				actions.get(id)!.run(accessor, editor, {});
			}
			editor.pushUndoStop();
		}
	};
}

/** Runs the commands of `comment.ts` one after the other in a view model. */
export function comments(input: Input): unknown {
	const service = createTwoLanguages(input.languages.map(index => ({ comments: commentRules[index] })));
	const registration = TokenizationRegistry.register(twoLanguageNames[0], twoLanguagesTokenizer) ?? Disposable.None;
	const { tabSize, indentSize } = input;
	const model = createModel(input.lines.join('\n'), service, { tabSize, indentSize, languages: twoLanguageNames });
	const { configuration, viewModel } = createViewModel(model, input.options, service);
	const execute = createCommentsEditor(model, configuration, viewModel, service);
	const isReadOnly = configuration.options.get(EditorOption.readOnly);
	const unexpectedErrorHandler = errorHandler.getUnexpectedErrorHandler();
	const errors: string[] = [];
	isCorrected = true;
	errorHandler.setUnexpectedErrorHandler(() => errors.push('unexpected'));
	try {
		if (input.tokenized > 0) {
			model.tokenization.forceTokenization(1 + input.tokenized % model.getLineCount());
		}
		const results = input.steps.map(([kind, argument]) => {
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
			return [false, model.getValue(), viewModel.getSelections().map(describeSelection)];
		});
		return [results, errors.length > 0];
	} finally {
		isCorrected = false;
		viewModel.dispose();
		model.dispose();
		errorHandler.setUnexpectedErrorHandler(unexpectedErrorHandler);
		registration.dispose();
	}
}
