import './browserStandIns.js';
import { Disposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { ICodeEditor } from '../../upstream/src/vs/editor/browser/editorBrowser.js';
import { EditorAction, EditorExtensionsRegistry } from '../../upstream/src/vs/editor/browser/editorExtensions.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { ICommand } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { ILanguageConfigurationService } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { ViewModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelImpl.js';
import '../../upstream/src/vs/editor/contrib/linesOperations/browser/linesOperations.js';
import { ServicesAccessor } from '../../upstream/src/vs/platform/instantiation/common/instantiation.js';
import { describeSelection } from './cursors.js';
import { createModel, createViewModel } from './cursorSetup.js';
import { createTwoLanguages, indentationLanguages, twoLanguageNames, twoLanguagesTokenizer } from './indentation.js';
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
	steps: [string, any][];
}

const actions = new Map<string, EditorAction>([...EditorExtensionsRegistry.getEditorActions()].map(action => [action.id, action]));

/** Runs an action by its id in an editor that has only what the actions ask for. The benchmark uses it too. */
export function createLinesEditor(model: TextModel, configuration: IEditorConfiguration, viewModel: ViewModel, service: ILanguageConfigurationService): (id: string, args?: unknown) => void {
	const isReadOnly = configuration.options.get(EditorOption.readOnly);
	const pushUndoStop = () => {
		if (!isReadOnly) {
			model.pushStackElement();
		}
	};
	const editor = {
		hasModel: () => true,
		getModel: () => model,
		getSelections: () => viewModel.getSelections(),
		getSelection: () => viewModel.getSelection(),
		getOption: (option: EditorOption) => configuration.options.get(option),
		_getViewModel: () => viewModel,
		pushUndoStop,
		executeCommands: (source: string, commands: ICommand[]) => viewModel.executeCommands(commands, source),
	} as unknown as ICodeEditor;
	const accessor = { get: (id: unknown) => id === ILanguageConfigurationService ? service : undefined } as unknown as ServicesAccessor;
	return (id, args) => {
		// The precondition of each of them.
		if (!isReadOnly) {
			actions.get(id)!.run(accessor, editor, args ?? {});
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
	const execute = createLinesEditor(model, configuration, viewModel, service);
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
