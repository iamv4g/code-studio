import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { TextEdit, TextReplacement } from '../../upstream/src/vs/editor/common/core/edits/textEdit.js';
import { TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { ILanguageService } from '../../upstream/src/vs/editor/common/languages/language.js';
import { EndOfLinePreference, EndOfLineSequence, FindMatch, IIdentifiedSingleEditOperation, IValidEditOperation } from '../../upstream/src/vs/editor/common/model.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { InternalModelContentChangeEvent, ModelRawChange, RawContentChangedType } from '../../upstream/src/vs/editor/common/textModelEvents.js';
import { IViewModel } from '../../upstream/src/vs/editor/common/viewModel.js';
import { TestLanguageConfigurationService } from '../../upstream/src/vs/editor/test/common/modes/testLanguageConfigurationService.js';
import { IInstantiationService } from '../../upstream/src/vs/platform/instantiation/common/instantiation.js';
import { UndoRedoGroup } from '../../upstream/src/vs/platform/undoRedo/common/undoRedo.js';
import { UndoRedoService } from '../../upstream/src/vs/platform/undoRedo/common/undoRedoService.js';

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
}

interface Input {
	text: string;
	options: { tabSize: number; indentSize: number | null; insertSpaces: boolean; detectIndentation: boolean; trimAutoWhitespace: boolean; crlf: boolean };
	actions: [string, number, string][];
	operations: Operation[];
}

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
	store.add(configurations.register('words', { wordPattern: /[a-z.]+/g }));
	const instantiationService = {
		createInstance: (constructor: any, ...args: unknown[]) =>
			new constructor(...args, languageService, configurations, instantiationService, { supportsLanguage: () => false }),
	} as unknown as IInstantiationService;

	const { crlf, indentSize, ...options } = input.options;
	const model = new TextModel(input.text, 'plaintext', {
		...options,
		indentSize: indentSize ?? 'tabSize',
		defaultEOL: crlf ? 2 : 1,
		isForSimpleWidget: false,
		largeFileOptimizations: true,
		bracketPairColorizationOptions: TextModel.DEFAULT_CREATION_OPTIONS.bracketPairColorizationOptions,
	}, null, undoRedoService, languageService, configurations, instantiationService);
	store.add(model);

	const state = () => model.isDisposed() ? 'disposed' : [
		model.getVersionId(), model.getAlternativeVersionId(), model.getValue(), model.canUndo(), model.canRedo(),
	];

	const counts = new Map<string, number>();
	const told = (name: string, event: unknown) => {
		log.push([name, event, state()]);
		const count = (counts.get(name) ?? 0) + 1;
		counts.set(name, count);
		for (const [listener, at, action] of input.actions) {
			if (listener === name && at === count) {
				act(action);
			}
		}
	};
	const viewModels = ['a', 'b'].map(name => ({
		onDidChangeContentOrInjectedText: (event: InternalModelContentChangeEvent) => {
			const raw = event.rawContentChangedEvent;
			told(name, [raw.changes.map(showRaw), raw.versionId, raw.isUndoing, raw.isRedoing, showSelections(raw.resultingSelection)]);
		},
		emitContentChangeEvent: (event: InternalModelContentChangeEvent) => told(`${name} emit`, event.contentChangedEvent.versionId),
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
			result = perform(model, operation) ?? null;
		} catch (error) {
			result = 'threw';
		}
		log.push([operation.kind, result, state()]);
	}
	if (!model.isDisposed()) {
		model.dispose();
	}
	log.push(model.isDisposed());
}

function perform(model: TextModel, operation: Operation): unknown {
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
		if (has(32) && has(1)) {
			throw new Thrown();
		}
		inverse = showInverse(operations);
		return has(8) ? cursors : operations.map(({ range }) => new Selection(range.endLineNumber, range.endColumn, range.startLineNumber, range.startColumn));
	};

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
				// Then upstream asks the part for the tokens, which the port does not have yet.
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
		default: {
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
	}
}
