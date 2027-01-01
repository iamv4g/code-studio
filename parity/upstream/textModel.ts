import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { TextEdit, TextReplacement } from '../../upstream/src/vs/editor/common/core/edits/textEdit.js';
import { StandardTokenType } from '../../upstream/src/vs/editor/common/encodedTokenAttributes.js';
import { IBackgroundTokenizationStore, ITokenizationSupport, TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { ILanguageService } from '../../upstream/src/vs/editor/common/languages/language.js';
import { EndOfLinePreference, EndOfLineSequence, FindMatch, IAttachedView, IIdentifiedSingleEditOperation, IModelDecoration, IModelDecorationOptions, IValidEditOperation, MinimapPosition, OverviewRulerLane } from '../../upstream/src/vs/editor/common/model.js';
import { SingleModelEditStackElement } from '../../upstream/src/vs/editor/common/model/editStack.js';
import { IntervalNode, SENTINEL } from '../../upstream/src/vs/editor/common/model/intervalTree.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { InternalModelContentChangeEvent, ModelInjectedTextChangedEvent, ModelRawChange, RawContentChangedType } from '../../upstream/src/vs/editor/common/textModelEvents.js';
import { AnnotationsUpdate } from '../../upstream/src/vs/editor/common/model/tokens/annotations.js';
import { TokenizerSyntaxTokenBackend } from '../../upstream/src/vs/editor/common/model/tokens/tokenizerSyntaxTokenBackend.js';
import { ContiguousMultilineTokensBuilder } from '../../upstream/src/vs/editor/common/tokens/contiguousMultilineTokensBuilder.js';
import { ContiguousTokensStore } from '../../upstream/src/vs/editor/common/tokens/contiguousTokensStore.js';
import { SparseMultilineTokens } from '../../upstream/src/vs/editor/common/tokens/sparseMultilineTokens.js';
import { OffsetRange } from '../../upstream/src/vs/editor/common/core/ranges/offsetRange.js';
import { IViewModel } from '../../upstream/src/vs/editor/common/viewModel.js';
import { TestLanguageConfigurationService } from '../../upstream/src/vs/editor/test/common/modes/testLanguageConfigurationService.js';
import { IInstantiationService } from '../../upstream/src/vs/platform/instantiation/common/instantiation.js';
import { UndoRedoGroup } from '../../upstream/src/vs/platform/undoRedo/common/undoRedo.js';
import { UndoRedoService } from '../../upstream/src/vs/platform/undoRedo/common/undoRedoService.js';
import { followBeforeTelling } from './editsWithinEdits.js';
import { readBrackets, readGuides } from './textModelBrackets.js';
import { commentTokenizer, showTokens, State } from './textModelTokens.js';

/**
 * Keeps a decoration in its place when its options move it to another tree, as
 * the port does. Upstream's `delete` leaves its offsets relative to the nodes
 * that were above it, and `insert` takes them from the start of the text;
 * port/notes/model.md has the reasons.
 *
 * This only acts when there is such a move with something to add. All else is
 * upstream's own. So this comparison proves nothing about this one case: a test
 * in text_model_decorations_test.dart does.
 */
const { _changeDecorationOptionsImpl: changeOptions } = TextModel.prototype as any;
(TextModel.prototype as any)._changeDecorationOptionsImpl = function (...args: unknown[]) {
	const trees = this._decorationsTree;
	trees.delete = (node: IntervalNode) => {
		let delta = 0;
		for (let child = node; child.parent !== SENTINEL; child = child.parent) {
			if (child === child.parent.right) {
				delta += child.parent.delta;
			}
		}
		Object.getPrototypeOf(trees).delete.call(trees, node);
		if (delta !== 0) {
			node.start += delta;
			node.end += delta;
			node.maxEnd = node.end;
		}
	};
	try {
		return changeOptions.apply(this, args);
	} finally {
		// The method of the class again.
		delete trees.delete;
	}
};

/**
 * Ends the background tokenizer that only verifies tokens when the new language has no tokenizer, as the port does.
 * Upstream lets it go on for the language that was left; port/notes/model.md has the reasons.
 */
const { todo_resetTokenization: resetTokenization } = TokenizerSyntaxTokenBackend.prototype;
TokenizerSyntaxTokenBackend.prototype.todo_resetTokenization = function (...args) {
	resetTokenization.apply(this, args);
	if (!this['_tokenizer']) {
		this['_debugBackgroundTokenizer'].clear();
	}
};

/**
 * Asks for the lines whose tokens are a guess before the listeners hear of them, as the port does. Upstream asks
 * afterwards, with the numbers the lines had before a listener changed the text.
 */
type Changes = ReturnType<ContiguousTokensStore['setMultilineTokens']>;
TokenizerSyntaxTokenBackend.prototype['refreshRange'] = function (startLineNumber, endLineNumber) {
	if (!this['_tokenizer']) {
		return;
	}
	const lineCount = this['_textModel'].getLineCount();
	const builder = new ContiguousMultilineTokensBuilder();
	const { heuristicTokens } = this['_tokenizer'].tokenizeHeuristically(builder, Math.max(1, Math.min(lineCount, startLineNumber)), Math.min(lineCount, endLineNumber));
	const { changes }: Changes = this['_tokens'].setMultilineTokens(builder.finalize(), this['_textModel']);
	if (heuristicTokens) {
		for (const { fromLineNumber, toLineNumber } of changes) {
			this['_backgroundTokenizer'].value?.requestTokens(fromLineNumber, toLineNumber + 1);
		}
	}
	if (changes.length > 0) {
		this['_onDidChangeTokens'].fire({ semanticTokensApplied: false, ranges: changes });
	}
	this['_defaultBackgroundTokenizer']?.checkFinished();
};

interface Operation {
	kind: number;
	offsets: number[];
	wild: [number, number, number, number][];
	texts: string[];
	flags: number;
	cursors: number[] | null;
	words: string;
	pattern: string;
	scopes: number[];
	decorations: number[];
}

interface Input {
	text: string;
	language: string;
	verifies: boolean;
	start: [number, number, number][];
	options: { tabSize: number; indentSize: number | null; insertSpaces: boolean; detectIndentation: boolean; trimAutoWhitespace: boolean; crlf: boolean; colorized: boolean; independent: boolean };
	reads: boolean;
	actions: [string, number, string][];
	operations: Operation[];
}

/** The decorations that the calls have made so far. */
interface Decorations {
	ids: string[];
	tracked: string | null;
}

/** What the calls hold on to for the tokens. */
interface Tokens {
	/** Where the background tokenizer of the language `words` writes to, as long as it is there. */
	background: IBackgroundTokenizationStore | null;
	view: IAttachedView | null;
}

/** The language `other` is tokenized by the model itself, `words` also has a tokenizer in the background. */
function registerTokenizers(log: unknown[], store: DisposableStore, verifies: boolean, tokens: Tokens): void {
	const words: ITokenizationSupport = {
		...commentTokenizer(log, 3, 2),
		backgroundTokenizerShouldOnlyVerifyTokens: verifies,
		createBackgroundTokenizer: (_, background) => {
			log.push('create');
			tokens.background = background;
			return {
				requestTokens: (start, end) => log.push(['requested', start, end]),
				reportMismatchingTokens: line => log.push(['mismatch', line]),
				dispose: () => {
					log.push('gone');
					tokens.background = null;
				},
			};
		},
	};
	store.add(TokenizationRegistry.register('other', commentTokenizer(log, 2, 3)));
	store.add(TokenizationRegistry.register('words', words));
}

const readTokens = (model: TextModel) => model.isDisposed() ? null :
	Array.from({ length: model.getLineCount() }, (_, i) => showTokens(model.tokenization.getLineTokens(i + 1)));

function readAllBrackets(model: TextModel): unknown {
	try {
		return model.isDisposed() ? null : readBrackets(model.bracketPairs, model.getFullModelRange(), 0);
	} catch {
		// A listener of the brackets can dispose of the model meanwhile.
		return 'threw';
	}
}

export function ignoreIfDisposed(text: { isDisposed(): boolean }, run: () => void): void {
	try {
		run();
	} catch (error) {
		if (!text.isDisposed() || (error as Error).message !== 'Model is disposed!') {
			throw error;
		}
	}
}

/**
 * The rule of the port: an edit or an undo ends without an error when a listener disposes of the model in the middle of
 * it. Upstream throws `Model is disposed!`.
 */
export function endQuietly(model: TextModel): void {
	const { _applyUndoRedoEdits, _commandManager } = model as any;
	model['_applyUndoRedoEdits'] = (...args) => ignoreIfDisposed(model, () => _applyUndoRedoEdits.apply(model, args));
	const { pushEditOperation } = _commandManager;
	_commandManager.pushEditOperation = (...args: unknown[]) => {
		let selections: Selection[] | null = null;
		ignoreIfDisposed(model, () => selections = pushEditOperation.apply(_commandManager, args));
		return selections;
	};
}

/**
 * Gives the colors of brackets three rules of the port, which port/notes/model.md explains:
 * - They follow the options of the model at once. Upstream tells the listeners of the decorations first, who still get
 *   the colors of the old options, and throws when one of them disposes of the model. This only acts inside of such a
 *   listener.
 * - All decorations include the brackets of the last line, which upstream leaves out.
 * - A query makes the tree of the brackets before it reads anything. Upstream makes it in the middle, so that the other
 *   decorations are in the wrong places when a listener edits the text then. This only acts in a query that makes
 *   the tree, which is the first one.
 */
export function followOptions(model: TextModel): void {
	const provider = model['_decorationProvider'];
	Object.defineProperty(provider, 'colorizationOptions', { get: () => model['_options'].bracketPairColorizationOptions, set: () => { } });
	provider.handleDidChangeOptions = () => { };
	provider.getAllDecorations = ownerId => provider.getDecorationsInRange(model.getFullModelRange(), ownerId);

	const prepare = () => {
		if (model.getOptions().bracketPairColorizationOptions.enabled) {
			model.bracketPairs.getBracketsInRange(new Range(1, 1, 1, 1));
		}
	};
	const { getLineDecorations, getLinesDecorations, getDecorationsInRange, getAllDecorations } = model;
	model.getLineDecorations = (...args) => {
		if (args[0] >= 1 && args[0] <= model.getLineCount()) {
			prepare();
		}
		return getLineDecorations.apply(model, args);
	};
	model.getLinesDecorations = (...args) => {
		prepare();
		return getLinesDecorations.apply(model, args);
	};
	model.getDecorationsInRange = (...args) => {
		if (!args[4]) {
			prepare();
		}
		return getDecorationsInRange.apply(model, args);
	};
	model.getAllDecorations = (...args) => {
		prepare();
		return getAllDecorations.apply(model, args);
	};
}

const rangesOf = (model: TextModel, { ids }: Decorations) =>
	model.isDisposed() ? null : ids.map(id => String(model.getDecorationRange(id)));

/** The number of a decoration in its model, without that of the model. The fonts of tokens are counted over all models, and a bracket has no number. */
const numberOf = (id: string) => id.startsWith('tokenization-font-') ? 'font' : id.startsWith('bracket') ? id : Number(id.split(';')[1]);

function optionsOf(code: number): IModelDecorationOptions {
	const has = (bit: number) => (code & bit) !== 0;
	return {
		description: String(code),
		after: has(1) ? { content: 'after' } : undefined,
		before: has(2) ? { content: 'before' } : undefined,
		lineHeight: has(4) ? 1.5 : undefined,
		fontFamily: has(8) ? 'serif' : undefined,
		overviewRuler: has(16) ? { color: '#ff0000', position: OverviewRulerLane.Center } : undefined,
		minimap: has(32) ? { color: '#ff0000', position: MinimapPosition.Inline } : undefined,
		glyphMarginClassName: has(64) ? 'glyph' : undefined,
		lineNumberClassName: has(128) ? 'number' : undefined,
		showIfCollapsed: has(256),
		collapseOnReplaceEdit: has(512),
		className: has(1024) ? 'squiggly-error' : 'other',
		stickiness: code >> 11,
	};
}

const showDecorations = (decorations: IModelDecoration[]) =>
	decorations.map(({ id, ownerId, range, options }) => [numberOf(id), ownerId, String(range), options.description, options.lineHeight ?? null, options.affectsFont ?? false, options.inlineClassName ?? null]);

const languages = ['null', 'plaintext', 'other', 'words'];

class Thrown extends Error { }

const showSelections = (selections: readonly Selection[] | null | undefined) => selections ? selections.map(String) : null;

function showRaw(change: ModelRawChange): unknown {
	switch (change.changeType) {
		case RawContentChangedType.Flush: return 'flush';
		case RawContentChangedType.EOLChanged: return 'eol';
		case RawContentChangedType.LineChanged: return ['changed', change.lineNumber, change.lineNumberPostEdit];
		case RawContentChangedType.LinesDeleted: return ['deleted', change.fromLineNumber, change.toLineNumber, change.lastUntouchedLinePostEdit];
		case RawContentChangedType.LinesInserted: return ['inserted', change.fromLineNumber, change.fromLineNumberPostEdit, change.count];
	}
}

const showMatch = (match: FindMatch | null) => match && [String(match.range), match.matches];

const showInverse = (edits: IValidEditOperation[] | void | null) => edits ? edits.map(edit => [String(edit.range), edit.text]) : null;

export function textModel(input: Input): unknown {
	const log: unknown[] = [];
	const store = new DisposableStore();
	const previous = errorHandler.getUnexpectedErrorHandler();
	errorHandler.setUnexpectedErrorHandler(error => log.push(['unexpected', error instanceof Thrown]));
	try {
		run(input, log, store);
		return log;
	} finally {
		store.dispose();
		errorHandler.setUnexpectedErrorHandler(previous);
	}
}

function run(input: Input, log: unknown[], store: DisposableStore): void {
	const undoRedoService = new UndoRedoService({} as any, { warn: () => log.push('warn'), error: () => log.push('error') } as any);
	const languageService = {
		languageIdCodec: {
			encodeLanguageId: (id: string) => Math.max(0, languages.indexOf(id)),
			decodeLanguageId: (id: number) => languages[id],
		},
		requestRichLanguageFeatures: (id: string) => log.push(['request', id]),
	} as unknown as ILanguageService;
	const configurations = store.add(new TestLanguageConfigurationService());
	store.add(configurations.register('words', { wordPattern: /[a-z.]+/g, brackets: [['{', '}'], ['[', ']'], ['(', ')']] }));
	store.add(configurations.register('other', { brackets: [['{', '}']] }));
	const instantiationService = {
		createInstance: (constructor: any, ...args: unknown[]) =>
			new constructor(...args, languageService, configurations, instantiationService, { supportsLanguage: () => false }),
	} as unknown as IInstantiationService;

	const tokens: Tokens = { background: null, view: null };
	registerTokenizers(log, store, input.verifies, tokens);
	const { crlf, indentSize, colorized, independent, ...options } = input.options;
	const model = new TextModel(input.text, input.language, {
		...options,
		indentSize: indentSize ?? 'tabSize',
		defaultEOL: crlf ? 2 : 1,
		isForSimpleWidget: false,
		largeFileOptimizations: true,
		bracketPairColorizationOptions: { enabled: colorized, independentColorPoolPerBracketType: independent },
	}, null, undoRedoService, languageService, configurations, instantiationService);
	store.add(model);
	followOptions(model);
	endQuietly(model);
	followBeforeTelling(model);

	const state = () => model.isDisposed() ? 'disposed' : [
		model.getVersionId(), model.getAlternativeVersionId(), model.getValue(), model.canUndo(), model.canRedo(),
	];

	const length = model.getValueLength();
	const decorations: Decorations = {
		ids: model.deltaDecorations([], input.start.map(([raw, size, code]) => {
			const offset = raw % (length + 1);
			return { range: Range.fromPositions(model.getPositionAt(offset), model.getPositionAt(offset + size)), options: optionsOf(code) };
		})),
		tracked: null,
	};
	const readRanges = () => rangesOf(model, decorations);

	const counts = new Map<string, number>();
	const told = (name: string, event: unknown) => {
		log.push([name, event, state(), ...(input.reads ? [readRanges(), readTokens(model), readAllBrackets(model)] : [])]);
		const count = (counts.get(name) ?? 0) + 1;
		counts.set(name, count);
		for (const [listener, at, action] of input.actions) {
			if (listener === name && at === count) {
				act(action);
			}
		}
	};
	const viewModels = ['a', 'b'].map(name => ({
		onDidChangeContentOrInjectedText: (event: InternalModelContentChangeEvent | ModelInjectedTextChangedEvent) => {
			if (event instanceof ModelInjectedTextChangedEvent) {
				told(name, event.changes.map(change => [change.lineNumber, change.lineNumberPostEdit]));
				return;
			}
			const raw = event.rawContentChangedEvent;
			told(name, [raw.changes.map(showRaw), raw.versionId, raw.isUndoing, raw.isRedoing, showSelections(raw.resultingSelection)]);
		},
		emitContentChangeEvent: (event: InternalModelContentChangeEvent | ModelInjectedTextChangedEvent) =>
			told(`${name} emit`, event instanceof InternalModelContentChangeEvent ? event.contentChangedEvent.versionId : null),
	}) as unknown as IViewModel);
	const act = (action: string) => {
		switch (action) {
			case 'throw': throw new Thrown();
			case 'edit': model.applyEdits([{ range: new Range(1, 1, 1, 1), text: 'X' }]); break;
			case 'push': model.pushEditOperations(null, [{ range: new Range(1, 1, 1, 2), text: 'Y\n' }], () => null); break;
			case 'undo': model.undo(); break;
			case 'setValue': model.setValue('new'); break;
			case 'unregister': model.unregisterViewModel(viewModels[1]); break;
			case 'dispose': model.dispose(); break;
			case 'decorate': decorations.ids.push(...model.deltaDecorations([], [{ range: new Range(1, 1, 1, 2), options: optionsOf(13) }])); break;
		}
	};
	viewModels.forEach(viewModel => model.registerViewModel(viewModel));
	for (const name of ['content', 'second']) {
		store.add(model.onDidChangeContent(event => told(name, [
			event.changes.map(change => [String(change.range), change.rangeOffset, change.rangeLength, change.text]),
			event.eol, event.versionId, event.isUndoing, event.isRedoing, event.isFlush, event.isEolChange,
			event.detailedReasons.map(reason => reason.metadata.source), event.detailedReasonsChangeLengths,
		])));
	}
	store.add(model.onDidChangeDecorations(event => told('decorations', [event.affectsMinimap, event.affectsOverviewRuler, event.affectsGlyphMargin, event.affectsLineNumber])));
	store.add(model.onDidChangeLineHeight(event => told('height', event.changes.map(change => [change.ownerId, numberOf(change.decorationId), change.lineNumber, change.lineHeightMultiplier]))));
	store.add(model.onDidChangeFont(event => told('font', event.changes.map(change => [change.ownerId, change.lineNumber]))));
	store.add(model.onDidChangeOptions(event => told('options', [event.tabSize, event.indentSize, event.insertSpaces, event.trimAutoWhitespace])));
	store.add(model.onDidChangeLanguage(event => told('language', [event.oldLanguage, event.newLanguage, event.source])));
	store.add(model.onDidChangeLanguageConfiguration(() => told('configuration', null)));
	store.add(model.onDidChangeTokens(event => told('tokens', [event.semanticTokensApplied, event.ranges.map(range => [range.fromLineNumber, range.toLineNumber])])));
	store.add(model.bracketPairs.onDidChange(() => told('brackets', null)));
	store.add(model.onDidChangeAttached(() => told('attached', model.isAttachedToEditor())));
	store.add(model.onWillDispose(() => told('dispose', null)));

	for (const operation of input.operations) {
		if (model.isDisposed()) {
			break;
		}
		let result: unknown;
		try {
			result = perform(model, operation, decorations, tokens) ?? null;
		} catch (error) {
			result = 'threw';
		}
		log.push([operation.kind, result, state()]);
	}
	log.push(readRanges(), readTokens(model), readAllBrackets(model));
	if (!model.isDisposed()) {
		model.dispose();
	}
	log.push(model.isDisposed());
}

function perform(model: TextModel, operation: Operation, decorations: Decorations, tokens: Tokens): unknown {
	const { kind, flags, texts, words } = operation;
	const has = (bit: number) => (flags & bit) !== 0;
	const length = model.getValueLength();
	const offsets = operation.offsets.map(offset => offset % (length + 1)).sort((a, b) => a - b);
	const wild = operation.wild.map(([a, b, c, d]) => new Range(a, b, c, d));
	const ranges = [...wild];
	for (let i = 0; i + 1 < offsets.length; i += 2) {
		ranges.push(Range.fromPositions(model.getPositionAt(offsets[i]), model.getPositionAt(offsets[i + 1])));
	}
	const edits: IIdentifiedSingleEditOperation[] = ranges.map((range, i) => ({
		range, text: texts[i % texts.length], forceMoveMarkers: has(1), isAutoWhitespaceEdit: has(2),
	}));
	const cursors = operation.cursors && operation.cursors.map(offset => {
		const position = model.getPositionAt(offset % (length + 1));
		return new Selection(position.lineNumber, 1, position.lineNumber, position.column);
	});
	let inverse: unknown = null;
	const computer = has(4) ? null : (operations: IValidEditOperation[]) => {
		if (model.isDisposed()) {
			return null; // The port does not ask for the cursors in a text that is gone.
		}
		if (has(32) && has(1)) {
			throw new Thrown();
		}
		inverse = showInverse(operations);
		return has(8) ? cursors : operations.map(({ range }) => new Selection(range.endLineNumber, range.endColumn, range.startLineNumber, range.startColumn));
	};

	const lineNumber = 1 + offsets.length % model.getLineCount();
	// Those of the ranges that are in one line
	const semantic = ranges.slice(wild.length).filter(range => !range.isEmpty() && range.startLineNumber === range.endLineNumber).map((range, i) => SparseMultilineTokens.create(
		range.startLineNumber, new Uint32Array([0, range.startColumn - 1, range.endColumn - 1, (i + 1) << 15 | 0b10000])));

	const codes = operation.decorations;
	const owner = flags % 3;

	switch (kind) {
		case 0: return showInverse(model.applyEdits(edits, true));
		case 1: return model.applyEdits(edits);
		case 2:
		case 3:
		case 4:
		case 5: {
			const selections = model.pushEditOperations(cursors, edits, computer, has(16) ? new UndoRedoGroup() : undefined);
			return [showSelections(selections), inverse];
		}
		case 6: return model.edit(new TextEdit(ranges.slice(wild.length).map((range, i) => new TextReplacement(range, texts[i % texts.length] ?? ''))));
		case 7: return model.pushStackElement();
		case 8: return model.popStackElement();
		case 9:
		case 10:
		case 11: model.undo(); return;
		case 12:
		case 13: model.redo(); return;
		case 14: return model.setValue(words);
		case 15: {
			const parts = [words, texts[0] ?? ''];
			return model.setValue({ read: () => parts.shift() ?? null });
		}
		case 16: return model.setEOL(has(1) ? EndOfLineSequence.CRLF : EndOfLineSequence.LF);
		case 17: return model.pushEOL(has(1) ? EndOfLineSequence.CRLF : EndOfLineSequence.LF);
		case 18: {
			model.updateOptions({
				tabSize: has(1) ? 1 + (flags >> 3) : undefined,
				indentSize: has(2) ? (has(8) ? 'tabSize' : 1 + (flags >> 4)) : undefined,
				insertSpaces: has(4) ? has(8) : undefined,
				trimAutoWhitespace: has(16) ? has(8) : undefined,
				bracketColorizationOptions: has(32) ? { enabled: has(1), independentColorPoolPerBracketType: has(2) } : undefined,
			});
			const { tabSize, indentSize, originalIndentSize, insertSpaces, trimAutoWhitespace, defaultEOL } = model.getOptions();
			const formatting = model.getFormattingOptions();
			return [tabSize, indentSize, originalIndentSize === 'tabSize', insertSpaces, trimAutoWhitespace, defaultEOL, formatting.tabSize, formatting.insertSpaces];
		}
		case 19: return model.detectIndentation(has(1), 1 + (flags >> 1));
		case 20: {
			const view = model.onBeforeAttached();
			const during = [model.isAttachedToEditor(), model.getAttachedEditorCount()];
			if (model.isDisposed()) {
				// Upstream throws then, and the port does nothing.
				return during;
			}
			model.onBeforeDetached(view);
			return [during, model.isAttachedToEditor(), model.getAttachedEditorCount()];
		}
		case 21: {
			model.setLanguage(['plaintext', 'other', 'words'][flags % 3], has(8) ? words : undefined);
			return model.getLanguageId();
		}
		case 22: return model.removeUnusualLineTerminators(cursors);
		case 23: return model._overwriteAlternativeVersionId(flags);
		case 24: return model._overwriteVersionId(model.getVersionId() + flags);
		case 25: return [
			...ranges.map(range => [
				...[EndOfLinePreference.TextDefined, EndOfLinePreference.LF, EndOfLinePreference.CRLF].map(eol => [
					model.getValueInRange(range, eol), model.getValueLengthInRange(range, eol), model.getCharacterCountInRange(range, eol),
				]),
				String(model.validateRange(range)),
				model.isValidRange(range),
				String(model.modifyPosition(range.getStartPosition(), flags - 16)),
			]),
			...ranges.flatMap(range => [range.getStartPosition(), range.getEndPosition()]).map(position => {
				const valid = model.validatePosition(position);
				const word = model.getWordAtPosition(position);
				const until = model.getWordUntilPosition(position);
				return [
					String(valid), model.getOffsetAt(position), String(model.getPositionAt(position.column)),
					word && [word.word, word.startColumn, word.endColumn], [until.word, until.startColumn, until.endColumn],
					model.getLanguageIdAtPosition(valid.lineNumber, valid.column),
				];
			}),
		];
		case 26: {
			const lines = [];
			for (let line = 1; line <= model.getLineCount(); line++) {
				lines.push([
					model.getLineContent(line), model.getLineLength(line), model.getLineMinColumn(line), model.getLineMaxColumn(line),
					model.getLineFirstNonWhitespaceColumn(line), model.getLineLastNonWhitespaceColumn(line), model.getLineIndentColumn(line),
				]);
			}
			const snapshot = model.createSnapshot(has(1));
			return [
				lines, model.getLinesContent(), model.getEOL(), model.getEndOfLineSequence(), String(model.getFullModelRange()), snapshot.read(), snapshot.read(),
				model.getValue(EndOfLinePreference.CRLF, true), model.getValueLength(EndOfLinePreference.LF, true), model.normalizeIndentation(words),
				model.mightContainRTL(), model.mightContainNonBasicASCII(), model.mightContainUnusualLineTerminators(), model.isDominatedByLongLines(),
				model.isTooLargeForSyncing(), model.isTooLargeForTokenization(), model.isTooLargeForHeapOperation(),
				model.equalsTextBuffer(model.getTextBuffer()),
			];
		}
		case 27: return TokenizationRegistry.handleChange([has(1) ? 'plaintext' : 'other', 'words']);
		case 28:
		case 29: {
			const { pattern } = operation;
			const start = ranges.length ? ranges[0].getStartPosition() : new Position(1, 1);
			const separators = has(4) ? ' .' : null;
			const scopes = [...ranges];
			for (let i = 0; i + 1 < operation.scopes.length; i += 2) {
				scopes.push(Range.fromPositions(...[0, 1].map(j => model.getPositionAt(operation.scopes[i + j] % (length + 1))) as [Position, Position]));
			}
			return [
				model.findMatches(pattern, has(16) || !scopes.length ? has(16) : scopes, has(1), has(2), separators, has(8), 1 + flags % 7).map(showMatch),
				showMatch(model.findNextMatch(pattern, start, has(1), has(2), separators, has(8))),
				showMatch(model.findPreviousMatch(pattern, start, has(1), has(2), separators, has(8))),
			];
		}
		case 30:
		case 31:
		case 32: {
			const all = decorations.ids.length;
			const old = decorations.ids.splice(0, all >= 100 && has(8) ? all - flags : flags % (all + 1));
			const fresh = [...ranges, ...(all >= 100 && has(4) ? old.toReversed().map(id => model.getDecorationRange(id)).filter(range => range !== null) : [])];
			// An id can be there twice, and one can be gone.
			const ids = [...old, ...(has(1) ? old.slice(0, 1) : []), ...(has(2) ? ['none'] : [])];
			decorations.ids.push(...model.deltaDecorations(ids, fresh.map((range, i) => ({ range, options: optionsOf(codes[i % codes.length]) })), owner));
			return;
		}
		case 33:
		case 34:
		case 35: return model.changeDecorations(accessor => {
			const { ids } = decorations;
			const range = ranges[0] ?? new Range(1, 1, 1, 2);
			if (ids.length) {
				const id = ids[flags % ids.length];
				if (has(1)) {
					accessor.changeDecoration(id, range);
				}
				if (has(2)) {
					accessor.changeDecorationOptions(id, optionsOf(codes[0]));
				}
				if (has(4)) {
					accessor.removeDecoration(id);
				}
			}
			if (has(8)) {
				ids.push(accessor.addDecoration(range, optionsOf(codes[codes.length - 1])));
			}
			if (has(16) && has(1)) {
				throw new Thrown();
			}
			return ids.length;
		}, owner);
		case 36: {
			const tracked = decorations.tracked = model._setTrackedRange(decorations.tracked, (ranges[0] ?? null) as Range, flags % 4);
			return tracked === null ? null : String(model._getTrackedRange(tracked));
		}
		case 37: return model.removeAllDecorationsWithOwnerId(1 + flags % 2);
		case 38: {
			const first = { range: new Range(1, 1, 1, 1), text: 'x\n' };
			const { ids } = decorations;
			model.applyEdits([first]);
			model.changeDecorations(accessor => {
				for (let i = ids.length; i-- > 0;) {
					if ((i + flags) % 3 === 0) {
						accessor.changeDecorationOptions(ids[i], optionsOf(codes[i % codes.length] ^ (has(8) ? 1 : 16)));
					}
				}
			}, owner);
			model.applyEdits([first]);
			return rangesOf(model, decorations);
		}
		case 42:
		case 43: return model.tokenization.forceTokenization(lineNumber);
		case 44: return model.tokenization.tokenizeIfCheap(lineNumber);
		case 45: return [
			model.tokenization.hasTokens, model.tokenization.backgroundTokenizationState - 1,
			model.tokenization.hasCompleteSemanticTokens(), model.tokenization.hasSomeSemanticTokens(),
			Array.from({ length: model.getLineCount() }, (_, i) => [model.tokenization.hasAccurateTokensForLine(i + 1), model.tokenization.isCheapToTokenize(i + 1)]),
			readTokens(model),
		];
		case 46: {
			const position = model.validatePosition(new Position(lineNumber, 1 + (flags >> 2)));
			try {
				return model.tokenization.getTokenTypeIfInsertingCharacter(lineNumber, 1 + (flags >> 2), has(1) ? '(' : 'x');
			} catch (error) {
				if (model.isDisposed() || position.lineNumber > model.getLineCount()) {
					// A listener of the tokens disposed of the model or took the line away. Upstream may throw then, and the
					// port has an answer.
					return StandardTokenType.Other;
				}
				throw error;
			}
		}
		case 47: return model.tokenization.tokenizeLinesAt(lineNumber, texts.map(text => text ?? ''))?.map(showTokens);
		case 48: return model.tokenization.setSemanticTokens(has(4) ? null : semantic, has(1));
		case 49: return model.tokenization.setPartialSemanticTokens(Range.fromPositions(model.getPositionAt(offsets[0] ?? 0), model.getPositionAt(offsets.at(-1) ?? length)), semantic);
		case 50: return model.tokenization.resetTokenization();
		case 51: {
			tokens.view ??= model.onBeforeAttached();
			tokens.view.setVisibleLines([{ startLineNumber: lineNumber, endLineNumber: lineNumber + (flags >> 4) }], !has(4));
			if (!model.isDisposed()) {
				// The port does not wait 50 ms with lines for which there is no tokenizer. When one comes, it gives a view its
				// tokens by itself; upstream does so too, and once more for the same lines when the 50 ms are over.
				const backend = (model.tokenization as any).tokens.get();
				if (!backend._tokenizer) {
					backend._attachedViewStates.get(tokens.view).runner.flush();
				}
			}
			return;
		}
		case 52: {
			if (tokens.view) {
				model.onBeforeDetached(tokens.view);
				tokens.view = null;
			}
			return;
		}
		case 53: {
			const builder = new ContiguousMultilineTokensBuilder();
			for (let line = lineNumber; line <= Math.min(model.getLineCount(), lineNumber + 2); line++) {
				builder.add(line, new Uint32Array([1, 2, model.getLineLength(line), (flags >> 3) << 15 | 3]));
			}
			return tokens.background?.setTokens(builder.finalize());
		}
		case 54: {
			tokens.background?.setEndState(lineNumber, new State(has(1), 0));
			return has(4) ? tokens.background?.backgroundTokenizationFinished() : undefined;
		}
		case 55:
		case 56: return tokens.background?.setFontInfo(AnnotationsUpdate.create(ranges.slice(wild.length).map(range =>
			new OffsetRange(model.getOffsetAt(range.getStartPosition()), model.getOffsetAt(range.getEndPosition()))
		).filter(range => !range.isEmpty).map((range, i) => {
			const code = flags + i;
			return {
				range,
				annotation: code % 4 === 0 ? undefined : {
					fontFamily: code & 4 ? ' Fira Code, serif' : undefined,
					fontSizeMultiplier: code & 8 ? 1.5 : code & 16 ? 2 : undefined,
					lineHeightMultiplier: code & 1 ? 2 : undefined,
				},
			};
		})));
		case 57:
		case 58:
		case 59: {
			const range = ranges[wild.length] ?? model.getFullModelRange();
			return [readBrackets(model.bracketPairs, range, flags), readGuides(model, range, flags)];
		}
		default: {
			const range = ranges[0] ?? model.getFullModelRange();
			// The first query can have a listener that changes the text: each answer is shown at once.
			const valid = () => model.validateRange(range);
			return [
				showDecorations(model.getDecorationsInRange(range, owner, has(8), has(16), has(4), has(32))),
				showDecorations(model.getLinesDecorations(range.startLineNumber, range.endLineNumber, owner, has(8), has(16))),
				showDecorations(model.getLineDecorations(range.startLineNumber, owner)),
				showDecorations(model.getAllDecorations(owner, has(8), has(16))),
				showDecorations(model.getAllMarginDecorations(owner)),
				showDecorations(model.getOverviewRulerDecorations(owner, has(8), has(16))),
				showDecorations(model.getInjectedTextDecorations(owner)),
				showDecorations(model.getCustomLineHeightsDecorations(owner)),
				showDecorations(model.getCustomLineHeightsDecorationsInRange(range, owner)),
				showDecorations(model.getFontDecorationsInRange(valid(), owner)),
				model.getLineInjectedText(valid().startLineNumber, owner).map(text => [text.ownerId, text.lineNumber, text.column, text.options.content, text.order]),
			];
		}
	}
}

/** Somebody who types; see `TypingScenario`. */
interface TypingInput {
	text: string;
	crlf: boolean;
	isLong: boolean;
	operations: [number, number, number, string, boolean][];
}

export function typing(input: TypingInput): unknown {
	const log: unknown[] = [];
	const previous = errorHandler.getUnexpectedErrorHandler();
	errorHandler.setUnexpectedErrorHandler(() => log.push('unexpected'));
	try {
		type(input, log);
		return log;
	} finally {
		errorHandler.setUnexpectedErrorHandler(previous);
	}
}

function type({ text, crlf, isLong, operations }: TypingInput, log: unknown[]): void {
	const undoRedoService = new UndoRedoService({} as any, { warn: () => log.push('warn'), error: () => log.push('error') } as any);
	const languageService = {
		languageIdCodec: { encodeLanguageId: (id: string) => Math.max(0, languages.indexOf(id)), decodeLanguageId: (id: number) => languages[id] },
		requestRichLanguageFeatures: (id: string) => log.push(['request', id]),
	} as unknown as ILanguageService;
	const configurations = new TestLanguageConfigurationService();
	const instantiationService = {
		createInstance: (constructor: any, ...args: unknown[]) =>
			new constructor(...args, languageService, configurations, instantiationService, { supportsLanguage: () => false }),
	} as unknown as IInstantiationService;
	const model = new TextModel(text, 'plaintext', {
		...TextModel.DEFAULT_CREATION_OPTIONS,
		tabSize: 4,
		indentSize: 'tabSize',
		insertSpaces: true,
		detectIndentation: false,
		trimAutoWhitespace: true,
		defaultEOL: crlf ? 2 : 1,
		isForSimpleWidget: false,
		largeFileOptimizations: true,
		bracketPairColorizationOptions: { enabled: false, independentColorPoolPerBracketType: false },
	}, null, undoRedoService, languageService, configurations, instantiationService);
	const elements = () => undoRedoService.getElements(model.uri).past as SingleModelEditStackElement[];
	let cursor = model.getValueLength();

	const edit = (edits: [number, number, string][]) => {
		let shown: string | null = null;
		const after = model.pushEditOperations(
			[Selection.fromPositions(model.getPositionAt(cursor))],
			edits.map(([start, end, text]) => ({
				range: Range.fromPositions(model.getPositionAt(start), model.getPositionAt(end)), text, forceMoveMarkers: true,
			})),
			inverse => {
				shown = inverse.map(({ range, text }) => `${range} ${text}`).join('');
				return [Selection.fromPositions(inverse[inverse.length - 1].range.getEndPosition())];
			},
		);
		cursor = model.getOffsetAt(after![0].getPosition());
		return shown;
	};
	const perform = (kind: number, place: number, count: number, text: string): unknown => {
		const length = model.getValueLength();
		cursor = Math.min(cursor, length);
		const before = Math.max(0, cursor - count);
		if (kind < 12) {
			return edit([[cursor, cursor, text]]);
		} else if (kind < 17) {
			return edit([[before, cursor, text]]);
		} else if (kind < 19) {
			return edit([[before, cursor, '']]);
		}
		switch (kind) {
			case 19: return edit([[cursor, Math.min(cursor + count, length), text]]);
			case 20: {
				const start = place % (length + 1);
				return edit([[start, Math.min(start + count, length), text]]);
			}
			case 21: {
				const half = Math.floor(cursor / 2);
				return edit([[half, half, count === 0 ? '' : text], [cursor, cursor, text]]);
			}
			case 22: cursor = place % (length + 1); break;
			case 23: model.pushStackElement(); break;
			case 24: model.popStackElement(); break;
			case 25: case 26: model.undo(); break;
			case 27: model.redo(); break;
			case 28: return elements().join('; ');
			case 29: {
				const size = elements().at(-1)?.heapSize(model.uri) ?? null;
				return isLong ? null : size;
			}
			case 30: return [
				String(model.validatePosition(model.getPositionAt(cursor))),
				model.getLineContent(model.getPositionAt(cursor).lineNumber),
			];
			default: model.pushEOL(count % 2 === 0 ? EndOfLineSequence.LF : EndOfLineSequence.CRLF);
		}
		return null;
	};
	const state = () => [
		model.getVersionId(), model.getAlternativeVersionId(), model.getValueLength(), model.mightContainRTL(),
		model.mightContainUnusualLineTerminators(), model.mightContainNonBasicASCII(), model.canUndo(), model.canRedo(),
	];
	log.push(state());
	for (const [kind, place, count, text, reads] of operations) {
		log.push([kind, perform(kind, place, count, text), state(), ...(reads ? [model.getValue()] : [])]);
	}
	log.push([model.getValue(), elements().join('; ')]);
	while (model.canUndo()) {
		model.undo();
		log.push(model.getValue());
	}
	while (model.canRedo()) {
		model.redo();
		log.push(model.getValue());
	}
	model.dispose();
	configurations.dispose();
}
