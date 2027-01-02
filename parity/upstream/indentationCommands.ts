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
import { IQuickInputService } from '../../upstream/src/vs/platform/quickinput/common/quickInput.js';
import { IModelService } from '../../upstream/src/vs/editor/common/services/model.js';
import { ModelService } from '../../upstream/src/vs/editor/common/services/modelService.js';
import { ViewModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelImpl.js';
import { AutoIndentOnPaste, AutoIndentOnPasteCommand } from '../../upstream/src/vs/editor/contrib/indentation/browser/indentation.js';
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
	eol: string;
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
	// An empty line has no token that tells.
	return (text === '' || model.tokenization.getLineTokens(line).getStandardTokenType(0) === StandardTokenType.String)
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
 * takes a comment for the statement below `if (x)`, and indents `{` there. `moved` has the new indentation of lines.
 */
function findIndentation(model: ITextModel, service: ILanguageConfigurationService, { above, outer }: { above: number; outer: number }, line: number, moved: Map<number, string>): string | undefined {
	const rules = new ProcessedIndentRulesSupport(model, service.getLanguageConfiguration(model.getLanguageId()).indentRulesSupport!, service);
	const indentsNext = (line: number) => rules.shouldIndentNextLine(line) && !rules.shouldIncrease(line);
	const indentationOf = (line: number) => moved.get(line) ?? /^[ \t]*/.exec(model.getLineContent(line))![0];
	const lastWithCode = (lines: number[]) => lines.filter(i => (hasCode(model, i) || isBlank(model, i) || rules.shouldIncrease(i) || rules.shouldDecrease(i)) && !rules.shouldIgnore(i) && !startsInString(model, i)).at(-1);
	const isBrace = (line: number) => /^[ \t]*\{/.test(model.getLineContent(line)) && !startsInString(model, line) && !startsInComment(model, line);
	/** The lines from `start` on that count. A blank line ends the wait for a statement, as in upstream. */
	const linesFrom = (start: number) => {
		const lines: number[] = [];
		let isBegun = false;
		/** Such a brace, and the lines below it as long as each indents the next one. */
		let block: number[] = [];
		for (let i = start; i < line; i++) {
			// The lines between the two bases say something only if they have code.
			if (i > start && i < above && (!hasCode(model, i) || startsInComment(model, i))) {
				continue;
			}
			if (!isBegun || (isBlank(model, i) || hasCode(model, i) || rules.shouldIncrease(i) || rules.shouldDecrease(i))) {
				lines.push(i);
				if (block.length > 0) {
					block = rules.shouldIgnore(i) || startsInString(model, i) || indentsNext(i) ? [...block, i] : [];
				}
			}
			isBegun ||= !rules.shouldIgnore(i);
			// `{ x =>` below `if (x)` has the indentation of the `if`, so that both indent the next line by one level only.
			const last = lastWithCode(lines.slice(0, -1));
			if (lines.at(-1) === i && last && isBrace(i) && indentsNext(last) && indentsNext(i)) {
				lines.pop();
				block = [i];
			}
		}
		// The brace has its new indentation already, and the next line goes on from that.
		return block.length > 0 ? block : lines;
	};
	// Whether the statement below the `if (x)` that is next above is still to come in `line`.
	let lines = linesFrom(above);
	if (lines.some(i => (i === above || hasCode(model, i) || isBlank(model, i)) && !rules.shouldIgnore(i) && !startsInString(model, i) && !indentsNext(i))) {
		lines = linesFrom(outer);
	}
	const old = /^[ \t]*/.exec(model.getLineContent(line))![0];
	if (isBrace(line)) {
		const last = lastWithCode(lines);
		if (last && indentsNext(last)) {
			const { tabSize, insertSpaces } = model.getOptions();
			const indentation = indentationOf(last);
			// In the same column, also if a tab is wider than a level.
			return indentation === old ? undefined : generateIndent(CursorColumns.visibleColumnFromColumn(indentation, indentation.length + 1, tabSize), tabSize, insertSpaces);
		}
	}
	lines.push(line);
	const real = (index: number) => lines[index - 1];
	const { tokenization } = model;
	const excerpt = {
		getLineCount: () => lines.length,
		getLineMaxColumn: (index: number) => model.getLineMaxColumn(real(index)),
		getLanguageId: () => model.getLanguageId(),
		getOptions: () => model.getOptions(),
		getLineContent: (index: number) => isBlank(model, real(index)) ? '' : indentationOf(real(index)) + model.getLineContent(real(index)).replace(/^[ \t]*/, ''),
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
export function createIndentationEditor(model: TextModel, configuration: IEditorConfiguration, viewModel: ViewModel, service: ILanguageConfigurationService, settings: Record<string, unknown> = {}, corrects = false, lists: unknown[] = []): (id: string, args?: { tabSize: number } | null) => void {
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
	/** Picks this size at once. Without one the user cancels, and the list is noted down. */
	let size: number | undefined;
	const quickInputService = {
		pick: (items: { label: string; description?: string }[], { placeHolder, activeItem }: { placeHolder: string; activeItem: { label: string } }) => {
			if (size === undefined) {
				lists.push([items.map(({ label, description }) => [label, description ?? null]), placeHolder, activeItem.label]);
			}
			return { then: (callback: (item?: { label: string }) => void) => callback(items.find(({ label }) => label === String(size))) };
		},
	};
	const services = new Map<unknown, unknown>([[IModelService, modelService], [IQuickInputService, quickInputService]]);
	const accessor = { get: (id: unknown) => services.get(id) ?? service } as unknown as ServicesAccessor;
	const hasRules = !!service.getLanguageConfiguration(model.getLanguageId()).indentRulesSupport;

	/**
	 * Uses upstream's function for one line after the other, from the line that is the base, so that the line above can be blank, a
	 * comment, inside of a string or the end of a statement below `if (x)`. Upstream fills lines without text, and takes the lines
	 * of a comment for code.
	 */
	const reindent = (blocks: [number, number][]) => {
		const shifts = new Map<number, number>();
		const moved = new Map<number, string>();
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
					const text = findIndentation(model, service, base, line, moved);
					if (text !== undefined && base.above < line) {
						corrected.push({ range: new Range(line, 1, line, old.length + 1), text, forceMoveMarkers: true });
						moved.set(line, text);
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
					const text = generateIndent(width(old) + shift, tabSize, insertSpaces);
					corrected.push({ range: new Range(line, 1, line, old.length + 1), text, forceMoveMarkers: true });
					moved.set(line, text);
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
	return (id, args) => {
		// The precondition of those that change the text.
		if (isReadOnly && /reindent|indentationTo/.test(id)) {
			return;
		}
		if (corrects && hasRules && id === 'editor.action.reindentselectedlines') {
			reindent(blocksOf(viewModel.getSelections()));
		} else if (corrects && hasRules && id === 'editor.action.reindentlines') {
			reindent([[1, model.getLineCount()]]);
		} else {
			size = args?.tabSize;
			const { setTimeout } = globalThis;
			// Upstream waits 50 ms before it opens the list.
			globalThis.setTimeout = ((callback: () => void, delay?: number, ...args: unknown[]) => delay === 50 ? callback() : setTimeout(callback, delay, ...args)) as any;
			try {
				actions.get(id)!.run(accessor, editor, {});
			} finally {
				globalThis.setTimeout = setTimeout;
			}
		}
	};
}

/** Runs the commands of `indentation.ts` one after the other in a view model. */
export function indentationCommands(input: Input): unknown {
	const service = createTwoLanguages(input.languages.map(index => indentationLanguages[index]));
	const registration = TokenizationRegistry.register(twoLanguageNames[0], longStringsTokenizer) ?? Disposable.None;
	const { tabSize, indentSize, insertSpaces } = input;
	const model = createModel(input.lines.join(input.eol), service, { tabSize, indentSize, insertSpaces, languages: twoLanguageNames });
	const { configuration, viewModel } = createViewModel(model, input.options, service);
	const lists: unknown[] = [];
	const execute = createIndentationEditor(model, configuration, viewModel, service, input.settings, true, lists);
	const isReadOnly = configuration.options.get(EditorOption.readOnly);
	/**
	 * Pastes, and calls upstream's `trigger` as the event does. Upstream takes the line behind whole lines for one of them, fills lines
	 * without text, and can look at tokens that are not there yet.
	 */
	const paste = (text: string) => {
		const start = viewModel.getSelection().getStartPosition();
		viewModel.paste(text, false, undefined, 'keyboard');
		const range = Range.fromPositions(start, viewModel.getSelection().getStartPosition());
		// One of several cursors can take the text of another away, so that the start is no more.
		if (!model.validateRange(range).equalsRange(range) || !model.tokenization.isCheapToTokenize(range.startLineNumber)) {
			return;
		}
		// Upstream takes a no-break space for white space in the first and the last line, and for text in those between.
		if (!/\S/.test(model.getValueInRange(range))) {
			return;
		}
		model.tokenization.forceTokenization(model.getLineCount());
		const none = () => Disposable.None;
		new AutoIndentOnPaste({
			onDidChangeConfiguration: none, onDidChangeModel: none, onDidChangeModelLanguage: none,
			getSelections: () => viewModel.getSelections(),
			getSelection: () => viewModel.getSelection(),
			getModel: () => model,
			getOption: (id: EditorOption) => configuration.options.get(id),
			pushUndoStop: () => { },
			executeCommand: (source: string, command: ICommand) => {
				const edits = ((command as any)._edits as { range: Range; text: string }[]).filter(({ range: { startLineNumber } }) =>
					/\S/.test(model.getLineContent(startLineNumber)) && !(startLineNumber === range.endLineNumber && startLineNumber > range.startLineNumber && range.startColumn === 1 && range.endColumn === 1));
				if (edits.length > 0) {
					model.pushStackElement();
					viewModel.executeCommand(new AutoIndentOnPasteCommand(edits, viewModel.getSelection()), source);
					model.pushStackElement();
				}
			},
		} as unknown as ICodeEditor, service).trigger(range);
	};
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
				case 'paste': if (!isReadOnly) { paste(argument); } model.tokenization.forceTokenization(model.getLineCount()); break;
				case 'undo': if (!isReadOnly) { model.undo(); } break;
				case 'redo': if (!isReadOnly) { model.redo(); } break;
				// How many lines have tokens then is not the same as in the port, and a paste asks for it.
				default: execute(kind, argument); model.tokenization.forceTokenization(model.getLineCount());
			}
			const options = model.getOptions();
			return [
				[false, model.getValue(), viewModel.getSelections().map(describeSelection)],
				model.getVersionId() !== version, options.tabSize, options.indentSize, options.insertSpaces,
			];
		});
		return [results, errors, lists];
	} finally {
		viewModel.dispose();
		model.dispose();
		errorHandler.setUnexpectedErrorHandler(unexpectedErrorHandler);
		registration.dispose();
	}
}
