import './browserStandIns.js';
import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { Disposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { ICodeEditor } from '../../upstream/src/vs/editor/browser/editorBrowser.js';
import { EditorExtensionsRegistry } from '../../upstream/src/vs/editor/browser/editorExtensions.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { ISingleEditOperation } from '../../upstream/src/vs/editor/common/core/editOperation.js';
import { CursorColumns } from '../../upstream/src/vs/editor/common/core/cursorColumns.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CommandExecutor } from '../../upstream/src/vs/editor/common/cursor/cursor.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { ICommand } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { StandardTokenType } from '../../upstream/src/vs/editor/common/encodedTokenAttributes.js';
import { TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { ILanguageConfigurationService } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { ProcessedIndentRulesSupport } from '../../upstream/src/vs/editor/common/languages/supports/indentationLineProcessor.js';
import { ITextModel } from '../../upstream/src/vs/editor/common/model.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { IModelService } from '../../upstream/src/vs/editor/common/services/model.js';
import { ModelService } from '../../upstream/src/vs/editor/common/services/modelService.js';
import { ViewModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelImpl.js';
import '../../upstream/src/vs/editor/contrib/indentation/browser/indentation.js';
import { generateIndent } from '../../upstream/src/vs/editor/contrib/indentation/common/indentUtils.js';
import { getReindentEditOperations } from '../../upstream/src/vs/editor/contrib/indentation/common/indentation.js';
import { ServicesAccessor } from '../../upstream/src/vs/platform/instantiation/common/instantiation.js';
import { describeSelection } from './cursors.js';
import { createModel, createViewModel } from './cursorSetup.js';
import { createTwoLanguages, indentationLanguages, longStringsTokenizer, twoLanguageNames } from './indentation.js';

interface Input {
	lines: string[];
	languages: [number, number];
	tabSize: number;
	indentSize: number | null;
	insertSpaces: boolean;
	options: Record<string, unknown>;
	settings: Record<string, unknown>;
	tokenized: number;
	steps: [string, any][];
}

// What VS Code gets wrong with these actions, and what the port does; port/notes/cursor.md has the cases, "Indentation of a
// text".

/** Leaves out edits that change nothing. */
const withoutEmptyEdits = (command: ICommand): ICommand => ({
	getEditOperations: (model, builder) => command.getEditOperations(model, {
		addEditOperation: (range, text, force) => {
			if (text !== model.getValueInRange(range)) {
				builder.addEditOperation(range, text, force);
			}
		},
		addTrackedEditOperation: undefined!,
		trackSelection: (selection, trackPreviousOnEmpty) => builder.trackSelection(selection, trackPreviousOnEmpty),
	}),
	computeCursorState: (model, helper) => command.computeCursorState(model, helper),
});

/** The blocks of lines of the selections, in the order of the text. */
function blocksOf(selections: Selection[]): [number, number][] {
	const lines = new Set<number>();
	for (const { startLineNumber, endLineNumber, endColumn } of selections) {
		const end = startLineNumber !== endLineNumber && endColumn === 1 ? endLineNumber - 1 : endLineNumber;
		for (let line = startLineNumber; line <= end; line++) {
			lines.add(line);
		}
	}
	return [...lines].filter(line => !lines.has(line - 1)).sort((a, b) => a - b).map(first => {
		let last = first;
		while (lines.has(last + 1)) { last++; }
		return [first, last];
	});
}

const isBlank = (model: ITextModel, line: number) => model.getLineFirstNonWhitespaceColumn(line) === 0;

function startsInString(model: ITextModel, line: number): boolean {
	const text = model.getLineContent(line);
	return model.tokenization.getLineTokens(line).getStandardTokenType(0) === StandardTokenType.String
		&& (/^\s/.test(text) || model.tokenization.tokenizeLinesAt(line, [` ${text}`])![0].getStandardTokenType(0) === StandardTokenType.String);
}

/** Whether something is left of a line without its comments. */
function hasCode(model: ITextModel, line: number): boolean {
	const tokens = model.tokenization.getLineTokens(line);
	let code = '';
	for (let i = 0; i < tokens.getCount(); i++) {
		code += tokens.getStandardTokenType(i) === StandardTokenType.Comment ? '' : tokens.getTokenText(i);
	}
	return /\S/.test(code);
}

/**
 * The indentation that upstream finds for `line` if the text has only the lines from `base` on that say something about it. It
 * takes a blank line or a comment for the statement below `if (x)`.
 */
function findIndentation(model: ITextModel, service: ILanguageConfigurationService, { above, outer }: { above: number; outer: number }, line: number): string | undefined {
	const rules = new ProcessedIndentRulesSupport(model, service.getLanguageConfiguration(model.getLanguageId()).indentRulesSupport!, service);
	// Whether the statement below the `if (x)` that is next above is still to come in `line`.
	let base = above;
	for (let i = above; i < line; i++) {
		if ((i === above || hasCode(model, i)) && !rules.shouldIgnore(i) && !startsInString(model, i) && (rules.shouldIncrease(i) || !rules.shouldIndentNextLine(i))) {
			base = outer;
		}
	}
	const lines: number[] = [];
	let isBegun = false;
	for (let i = base; i < line; i++) {
		if (!isBegun || hasCode(model, i) || !isBlank(model, i) && (rules.shouldIncrease(i) || rules.shouldDecrease(i))) {
			lines.push(i);
		}
		isBegun ||= !rules.shouldIgnore(i);
	}
	lines.push(line);
	const real = (index: number) => lines[index - 1];
	const { tokenization } = model;
	const excerpt = {
		getLineCount: () => lines.length,
		getLineMaxColumn: (index: number) => model.getLineMaxColumn(real(index)),
		getLanguageId: () => model.getLanguageId(),
		getOptions: () => model.getOptions(),
		getLineContent: (index: number) => isBlank(model, real(index)) ? '' : model.getLineContent(real(index)),
		tokenization: {
			getLineTokens: (index: number) => tokenization.getLineTokens(real(index)),
			getLanguageId: () => tokenization.getLanguageId(),
			getLanguageIdAtPosition: (index: number, column: number) => tokenization.getLanguageIdAtPosition(real(index), column),
			forceTokenization: (index: number) => tokenization.forceTokenization(real(index)),
			isCheapToTokenize: () => true,
			tokenizeIfCheap: () => { },
			tokenizeLinesAt: (index: number, texts: string[]) => tokenization.tokenizeLinesAt(real(index), texts),
		},
	} as unknown as ITextModel;
	return getReindentEditOperations(excerpt, service, 1, lines.length).find(edit => edit.range.startLineNumber === lines.length)?.text ?? undefined;
}

/** Whether a comment of a line above goes on. The state behind the line above says it, whatever the line has. */
const startsInComment = (model: ITextModel, line: number) => line > 1
	&& model.tokenization.tokenizeLinesAt(line, ['x'])![0].getStandardTokenType(0) === StandardTokenType.Comment;

/**
 * The next line above `first` that counts, and the line from which the indentation follows when the statement of that one has ended.
 * They are different lines below `if (x)`.
 */
function findBase(model: ITextModel, service: ILanguageConfigurationService, first: number): { above: number; outer: number } {
	const rules = new ProcessedIndentRulesSupport(model, service.getLanguageConfiguration(model.getLanguageId()).indentRulesSupport!, service);
	const above = (line: number) => {
		do { line--; } while (line > 0 && (!hasCode(model, line) || rules.shouldIgnore(line) || startsInString(model, line) || startsInComment(model, line)));
		return line;
	};
	const start = above(first);
	let base = start;
	const indentsNext = (line: number) => line > 0 && rules.shouldIndentNextLine(line) && !rules.shouldIncrease(line);
	if (base > 0 && !rules.shouldIncrease(base)) {
		while (!rules.shouldDecrease(base) && indentsNext(above(base))) {
			base = above(base);
		}
	}
	return { above: Math.max(start, 1), outer: Math.max(base, 1) };
}

const actions = new Map([...EditorExtensionsRegistry.getEditorActions()].map(action => [action.id, action]));
/** Runs an action by its id in an editor that has only what the actions ask for. The benchmark uses it too, without the corrections. */
export function createIndentationEditor(model: TextModel, configuration: IEditorConfiguration, viewModel: ViewModel, service: ILanguageConfigurationService, settings: Record<string, unknown> = {}, corrects = false): (id: string) => void {
	const isReadOnly = configuration.options.get(EditorOption.readOnly);
	const executeCommands = (source: string, commands: ICommand[]) => {
		const selections = viewModel.getSelections();
		if (!corrects || selections.length === 1) {
			viewModel.executeCommands(corrects ? commands.map(withoutEmptyEdits) : commands, source);
			return;
		}
		// Upstream moves only the first cursor. So each one is the only one of a text of its own.
		const edits: ISingleEditOperation[] = [];
		commands[0].getEditOperations(model, { addEditOperation: (range: Range, text: string | null) => edits.push({ range, text }), addTrackedEditOperation: undefined!, trackSelection: () => '' } as any);
		const { tabSize } = model.getOptions();
		const Command = commands[0].constructor as new (selection: Selection, tabSize: number) => ICommand;
		const moved = selections.map(selection => {
			const copy = createModel(model.getValue(), service);
			const result = CommandExecutor.executeCommands(copy, [selection], [withoutEmptyEdits(new Command(selection, tabSize))]);
			copy.dispose();
			return result ? result[0] : selection;
		});
		const execute = CommandExecutor.executeCommands;
		CommandExecutor.executeCommands = (model, selectionsBefore, _commands, reason) => {
			const changes = edits.filter(edit => edit.text !== model.getValueInRange(edit.range));
			return changes.length > 0 ? model.pushEditOperations(selectionsBefore, changes, () => moved, undefined, reason) : null;
		};
		try {
			viewModel.executeCommands(commands, source);
		} finally {
			CommandExecutor.executeCommands = execute;
		}
	};
	const editor = {
		getModel: () => model,
		getSelection: () => viewModel.getSelection(),
		getSelections: () => viewModel.getSelections(),
		pushUndoStop: () => model.pushStackElement(),
		executeCommands,
		executeEdits: (source: string, edits: ISingleEditOperation[]) => viewModel.executeEdits(source, edits, () => null, undefined!),
	} as unknown as ICodeEditor;
	const modelService = { getCreationOptions: () => (ModelService as any)._readModelOptions({ editor: settings }, false) };
	const accessor = { get: (id: unknown) => id === IModelService ? modelService : service } as unknown as ServicesAccessor;
	const hasRules = !!service.getLanguageConfiguration(model.getLanguageId()).indentRulesSupport;

	/**
	 * Uses upstream's function for one line after the other, from the line that is the base, so that the line above can be blank, a
	 * comment, inside of a string or the end of a statement below `if (x)`. Upstream fills lines without text, and takes the lines
	 * of a comment for code.
	 */
	const reindent = (blocks: [number, number][]) => {
		const shifts = new Map<number, number>();
		const width = (indentation: string) => CursorColumns.visibleColumnFromColumn(indentation, indentation.length + 1, model.getOptions().tabSize);
		const corrected: ISingleEditOperation[] = [];
		let base = { above: 0, outer: 0 }, previous = 0;
		for (const [first, last] of blocks) {
			// Otherwise a line of 2048 characters and more has no tokens yet, and counts as if it were not inside of a string.
			model.tokenization.forceTokenization(model.getLineCount());
			const ownBase = findBase(model, service, first);
			// What the block before has found out goes on, as in one block.
			base = ownBase.above > previous ? ownBase : base;
			previous = last;
			for (let line = first; line <= last; line++) {
				if (isBlank(model, line)) {
					continue;
				}
				const old = /^[ \t]*/.exec(model.getLineContent(line))![0];
				if (!startsInComment(model, line)) {
					const text = findIndentation(model, service, base, line);
					if (text !== undefined && base.above < line) {
						corrected.push({ range: new Range(line, 1, line, old.length + 1), text, forceMoveMarkers: true });
						shifts.set(line, width(text) - width(old));
					}
					continue;
				}
				// The lines of the comment move as one, as far as there is room for it.
				let start = line - 1;
				while (isBlank(model, start) || startsInComment(model, start)) { start--; }
				let end = line;
				while (end < model.getLineCount() && (isBlank(model, end + 1) || startsInComment(model, end + 1))) { end++; }
				let room = Infinity;
				for (let i = Math.max(start + 1, 1); i <= end; i++) {
					room = isBlank(model, i) ? room : Math.min(room, width(/^[ \t]*/.exec(model.getLineContent(i))![0]));
				}
				const shift = Math.max(shifts.get(start) ?? 0, -room);
				if (shift) {
					const { tabSize, insertSpaces } = model.getOptions();
					corrected.push({ range: new Range(line, 1, line, old.length + 1), text: generateIndent(width(old) + shift, tabSize, insertSpaces), forceMoveMarkers: true });
				}
			}
		}
		const edits = corrected.filter(edit => edit.text !== model.getValueInRange(edit.range));
		if (edits.length > 0) {
			model.pushStackElement();
			viewModel.executeEdits('reindent', edits, () => null, undefined!);
			model.pushStackElement();
		}
	};
	return id => {
		// The precondition of each of them but one.
		if (isReadOnly && id !== 'editor.action.detectIndentation') {
			return;
		}
		if (corrects && hasRules && id === 'editor.action.reindentselectedlines') {
			reindent(blocksOf(viewModel.getSelections()));
		} else if (corrects && hasRules && id === 'editor.action.reindentlines') {
			reindent([[1, model.getLineCount()]]);
		} else {
			actions.get(id)!.run(accessor, editor, {});
		}
	};
}

/** Runs the commands of `indentation.ts` one after the other in a view model. */
export function indentationCommands(input: Input): unknown {
	const service = createTwoLanguages(input.languages.map(index => indentationLanguages[index]));
	const registration = TokenizationRegistry.register(twoLanguageNames[0], longStringsTokenizer) ?? Disposable.None;
	const { tabSize, indentSize, insertSpaces } = input;
	const model = createModel(input.lines.join('\n'), service, { tabSize, indentSize, insertSpaces, languages: twoLanguageNames });
	const { configuration, viewModel } = createViewModel(model, input.options, service);
	const execute = createIndentationEditor(model, configuration, viewModel, service, input.settings, true);
	const isReadOnly = configuration.options.get(EditorOption.readOnly);
	const unexpectedErrorHandler = errorHandler.getUnexpectedErrorHandler();
	const errors: string[] = [];
	errorHandler.setUnexpectedErrorHandler(() => errors.push('unexpected'));
	try {
		if (input.tokenized > 0) {
			model.tokenization.forceTokenization(1 + input.tokenized % model.getLineCount());
		}
		const results = input.steps.map(([kind, argument]) => {
			const version = model.getVersionId();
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
			const options = model.getOptions();
			return [
				[false, model.getValue(), viewModel.getSelections().map(describeSelection)],
				model.getVersionId() !== version, options.tabSize, options.indentSize, options.insertSpaces,
			];
		});
		return [results, errors];
	} finally {
		viewModel.dispose();
		model.dispose();
		errorHandler.setUnexpectedErrorHandler(unexpectedErrorHandler);
		registration.dispose();
	}
}
