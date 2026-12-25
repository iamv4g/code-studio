import { Event } from '../../upstream/src/vs/base/common/event.js';
import { IdentityCoordinatesConverter } from '../../upstream/src/vs/editor/common/coordinatesConverter.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorsController } from '../../upstream/src/vs/editor/common/cursor/cursor.js';
import { DeleteOperations } from '../../upstream/src/vs/editor/common/cursor/cursorDeleteOperations.js';
import { CursorConfiguration, EditOperationType } from '../../upstream/src/vs/editor/common/cursorCommon.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { ICommand } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { MetadataConsts } from '../../upstream/src/vs/editor/common/encodedTokenAttributes.js';
import { EncodedTokenizationResult, IBackgroundTokenizationStore, IState, ITokenizationSupport } from '../../upstream/src/vs/editor/common/languages.js';
import { ILanguageService } from '../../upstream/src/vs/editor/common/languages/language.js';
import { ILanguageConfigurationService, ResolvedLanguageConfiguration } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { nullTokenizeEncoded } from '../../upstream/src/vs/editor/common/languages/nullTokenize.js';
import { ITextBufferFactory } from '../../upstream/src/vs/editor/common/model.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { ViewModelEventsCollector } from '../../upstream/src/vs/editor/common/viewModelEventDispatcher.js';
import { IInstantiationService } from '../../upstream/src/vs/platform/instantiation/common/instantiation.js';
import { UndoRedoService } from '../../upstream/src/vs/platform/undoRedo/common/undoRedoService.js';
import { computeOptions } from '../upstream/cursorSetup.js';
import { indentationLanguages } from '../upstream/indentation.js';

class State implements IState {
	constructor(readonly comment: boolean) { }
	clone(): IState { return this; }
	equals(other: IState): boolean { return other instanceof State && other.comment === this.comment; }
}
const states = [new State(false), new State(true)];

/** Gives each word, number, text and comment a token, and a line of more than 20000 characters a single one, as VS Code. */
export class Tokenizer implements ITokenizationSupport {
	/** Where the background says that it is done. */
	store!: IBackgroundTokenizationStore;

	createBackgroundTokenizer(_model: unknown, store: IBackgroundTokenizationStore) {
		this.store = store;
		return { requestTokens: () => { }, dispose: () => { } };
	}

	getInitialState(): IState { return states[0]; }

	tokenize(): never { throw new Error(); }

	tokenizeEncoded(line: string, _hasEOL: boolean, state: IState): EncodedTokenizationResult {
		const length = line.length;
		if (length > 20000) {
			return nullTokenizeEncoded(1, state);
		}
		let inComment = (state as State).comment;
		const tokens: number[] = [];
		let last = -1;
		let i = 0;
		do {
			const start = i;
			const c = i < length ? line.charCodeAt(i) : 32;
			const next = i + 1 < length ? line.charCodeAt(i + 1) : 0;
			let type = 0;
			let color = 6;
			if (inComment || c === 47 && next === 42) {
				const end = line.indexOf('*/', inComment ? i : i + 2);
				inComment = end === -1;
				i = inComment ? length : end + 2;
				type = 1;
				color = 2;
			} else if (c === 47 && next === 47) {
				i = length;
				type = 1;
				color = 2;
			} else if (c === 34) {
				const end = line.indexOf('"', i + 1);
				i = end === -1 ? length : end + 1;
				type = 2;
				color = 3;
			} else if (isLetter(c)) {
				do {
					i++;
				} while (i < length && isLetter(line.charCodeAt(i)));
				color = 4;
			} else if (c >= 48 && c <= 57) {
				do {
					i++;
				} while (i < length && line.charCodeAt(i) >= 48 && line.charCodeAt(i) <= 57);
				color = 5;
			} else if (c === 32) {
				do {
					i++;
				} while (i < length && line.charCodeAt(i) === 32);
				color = 1;
			} else {
				i++;
			}
			const metadata = 1 | type << 8 | MetadataConsts.BALANCED_BRACKETS_MASK | color << 15 | 2 << 24;
			if (metadata !== last) {
				tokens.push(start, metadata);
				last = metadata;
			}
		} while (i < length);
		return new EncodedTokenizationResult(new Uint32Array(tokens), [], states[inComment ? 1 : 0]);
	}
}

const isLetter = (c: number) => c >= 97 && c <= 122 || c >= 65 && c <= 90 || c === 95 || c > 127;

const languageService = {
	languageIdCodec: { encodeLanguageId: () => 1, decodeLanguageId: () => 'code' },
	requestRichLanguageFeatures: () => { },
} as unknown as ILanguageService;
/** The brackets and the rules for the indentation are those of TypeScript. */
const configuration = new ResolvedLanguageConfiguration('code', indentationLanguages[0]);
const configurations = {
	onDidChange: Event.None,
	getLanguageConfiguration: () => configuration,
} as unknown as ILanguageConfigurationService;
const instantiationService = {
	createInstance: (constructor: any, ...args: unknown[]) =>
		new constructor(...args, languageService, configurations, instantiationService, { supportsLanguage: () => false }),
} as unknown as IInstantiationService;

/** With what VS Code does when it opens a file: it guesses the indentation and shows the colors of the brackets. */
export const createCodeModel = (source: ITextBufferFactory) => new TextModel(source, 'code', {
	...TextModel.DEFAULT_CREATION_OPTIONS,
	detectIndentation: true,
	isForSimpleWidget: false,
	largeFileOptimizations: true,
	bracketPairColorizationOptions: { enabled: true, independentColorPoolPerBracketType: false },
}, null, new UndoRedoService({} as any, {} as any), languageService, configurations, instantiationService);

/** Reads what a view of 50 lines around `position` reads after a key: the line of the cursor or `all` lines, the decorations with the colors of the brackets, the partner of a bracket and the guides. */
export function readView(model: TextModel, position: Position, all = false): number {
	const line = position.lineNumber;
	const first = Math.max(1, line - 25);
	const last = Math.min(model.getLineCount(), first + 49);
	model.tokenization.forceTokenization(last);
	let sum = 0;
	for (let i = all ? first : line; i <= (all ? last : line); i++) {
		const tokens = model.tokenization.getLineTokens(i);
		for (let j = 0; j < tokens.getCount(); j++) {
			sum += tokens.getEndOffset(j) + tokens.getForeground(j);
		}
		sum += model.getLineContent(i).length;
	}
	for (const { range } of model.getDecorationsInRange(new Range(first, 1, last, model.getLineMaxColumn(last)))) {
		sum += range.startColumn;
	}
	sum += model.bracketPairs.matchBracket(position)?.[0].startColumn ?? 0;
	for (const guides of model.guides.getLinesIndentGuides(first, last)) {
		sum += guides;
	}
	return sum + model.guides.getActiveIndentGuide(line, first, last).indent;
}

/** As much of a view model as the cursors need, with the text as it is. */
export class Editor {
	readonly cursors: CursorsController;
	private readonly config: CursorConfiguration;
	private collector: ViewModelEventsCollector | null = null;

	constructor(readonly model: TextModel) {
		this.config = new CursorConfiguration('code', model.getOptions(), { options: computeOptions({}) } as any, configurations);
		this.cursors = new CursorsController(model, model, new IdentityCoordinatesConverter(model), this.config);
		this.cursors.setHasFocus(true);
		model.registerViewModel({
			onDidChangeContentOrInjectedText: () => { },
			emitContentChangeEvent: (event: any) => this.collect(events => this.cursors.onModelContentChanged(events, event)),
		} as any);
	}

	private collect(callback: (events: ViewModelEventsCollector) => void): void {
		if (this.collector) {
			callback(this.collector);
			return;
		}
		callback(this.collector = new ViewModelEventsCollector());
		this.collector = null;
	}

	/** Shows the text at the cursor. */
	show(): number {
		return readView(this.model, this.cursors.getSelection().getPosition());
	}

	select(selection: Selection): void {
		this.collect(events => this.cursors.setSelections(events, 'api', [selection], CursorChangeReason.Explicit));
	}

	type(text: string): void {
		this.collect(events => this.cursors.type(events, text, 'keyboard'));
	}

	paste(text: string): void {
		this.collect(events => this.cursors.paste(events, text, false, null, 'keyboard'));
	}

	deleteLeft(): void {
		const [shouldPushStackElementBefore, commands] = DeleteOperations.deleteLeft(this.cursors.getPrevEditOperationType(), this.config, this.model, this.cursors.getSelections(), this.cursors.getAutoClosedCharacters());
		if (shouldPushStackElementBefore) {
			this.model.pushStackElement();
		}
		this.collect(events => this.cursors.executeCommands(events, commands as ICommand[], 'delete'));
		this.cursors.setPrevEditOperationType(EditOperationType.DeletingLeft);
	}
}
