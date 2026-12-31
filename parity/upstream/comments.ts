import './browserStandIns.js';
import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { Disposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { ICodeEditor } from '../../upstream/src/vs/editor/browser/editorBrowser.js';
import { EditorExtensionsRegistry } from '../../upstream/src/vs/editor/browser/editorExtensions.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { EditOperation, ISingleEditOperation } from '../../upstream/src/vs/editor/common/core/editOperation.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { ICommand, IEditOperationBuilder } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { CommentRule } from '../../upstream/src/vs/editor/common/languages/languageConfiguration.js';
import { ILanguageConfigurationService } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { ITextModel } from '../../upstream/src/vs/editor/common/model.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { ViewModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelImpl.js';
import { BlockCommentCommand } from '../../upstream/src/vs/editor/contrib/comment/browser/blockCommentCommand.js';
import '../../upstream/src/vs/editor/contrib/comment/browser/comment.js';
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

// A comment with a single space, or with an end token that begins with one directly behind the start token: upstream counts the
// space twice, and takes away a character on each side of the comment.
const prototype = BlockCommentCommand.prototype as unknown as { _usedEndToken: string | null; _createOperationsForBlockComment(selection: Range, startToken: string, endToken: string, insertSpace: boolean, model: ITextModel, builder: IEditOperationBuilder): void };
const createOperations = prototype._createOperationsForBlockComment;
const createRemoveOperations = BlockCommentCommand._createRemoveBlockCommentOperations;
let running: ITextModel | null = null;
prototype._createOperationsForBlockComment = function (selection, startToken, endToken, insertSpace, model, builder) {
	// Two tokens in one, such as `/*\/`, which upstream takes for a comment.
	if (selection.isSingleLine()) {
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
	if (running && startToken.endsWith(' ') && endToken.startsWith(' ')) {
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
			actions.get(id)!.run(accessor, editor, {});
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
		return [results, errors];
	} finally {
		viewModel.dispose();
		model.dispose();
		errorHandler.setUnexpectedErrorHandler(unexpectedErrorHandler);
		registration.dispose();
	}
}
