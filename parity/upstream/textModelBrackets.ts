import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { DisposableStore, IDisposable, MutableDisposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { EncodedTokenizationResult, IBackgroundTokenizationStore, IState, ITokenizationSupport, TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { ILanguageService } from '../../upstream/src/vs/editor/common/languages/language.js';
import { CharacterPair, LanguageConfiguration } from '../../upstream/src/vs/editor/common/languages/languageConfiguration.js';
import { BracketPairsTextModelPart } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsImpl.js';
import { TextAstNode } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/ast.js';
import { lengthDiff } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/length.js';
import { SmallImmutableSet } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/smallImmutableSet.js';
import { ITokenizerSource, TextBufferTokenizer, Token, TokenKind } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/tokenizer.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { BracketPairInfo, IBracketPairsTextModelPart, IFoundBracket } from '../../upstream/src/vs/editor/common/textModelBracketPairs.js';
import { IModelTokensChangedEvent } from '../../upstream/src/vs/editor/common/textModelEvents.js';
import { BracketGuideOptions, IndentGuide } from '../../upstream/src/vs/editor/common/textModelGuides.js';
import { BracketsUtils } from '../../upstream/src/vs/editor/common/languages/supports/richEditBrackets.js';
import { TestLanguageConfigurationService } from '../../upstream/src/vs/editor/test/common/modes/testLanguageConfigurationService.js';
import { IInstantiationService } from '../../upstream/src/vs/platform/instantiation/common/instantiation.js';
import { UndoRedoService } from '../../upstream/src/vs/platform/undoRedo/common/undoRedoService.js';
import { followOptions } from './textModel.js';

/**
 * Ends the text at the end of the last line when its tokens end before, as the port does. Upstream then returns an
 * empty text again and again and never comes to an end; port/notes/model.md has the reasons.
 *
 * This only acts when there is such a line, in fewer than 1 of 1000 inputs. So this comparison proves nothing about
 * them: a test in tokenizer_test.dart does.
 */
const emptySource: ITokenizerSource = { getValue: () => '', getLineCount: () => 1, getLineLength: () => 0, tokenization: undefined! };
const reader = Object.getPrototypeOf(new TextBufferTokenizer(emptySource, undefined!)['reader']);
const { read } = reader;
reader.read = function () {
	const { lineIdx, lineCharOffset } = this;
	const token: Token | null = read.call(this);
	if (token?.kind !== TokenKind.Text || this.peekedToken || this.lineIdx !== this.textBufferLineCount - 1
		|| this.lineTokenOffset < this.lineTokens.getCount() || this.lineCharOffset >= this.textBufferLastLineLength) {
		return token;
	}
	this.lineCharOffset = this.textBufferLastLineLength;
	const length = lengthDiff(lineIdx, lineCharOffset, this.lineIdx, this.lineCharOffset);
	return new Token(length, TokenKind.Text, -1, SmallImmutableSet.getEmpty(), new TextAstNode(length));
};

interface Configuration {
	brackets: CharacterPair[] | null;
	colorized: CharacterPair[] | null;
	offSide: boolean;
}

interface Input {
	text: string;
	language: number;
	configurations: Configuration[];
	tabSize: number;
	indentSize: number;
	colorized: boolean;
	independent: boolean;
	maxLength: number;
	operations: { kind: number; offsets: number[]; texts: string[]; flags: number; configuration: Configuration }[];
}

const toConfiguration = ({ brackets, colorized, offSide }: Configuration): LanguageConfiguration => ({
	brackets: brackets ?? undefined, colorizedBracketPairs: colorized ?? undefined, folding: { offSide },
});

/** Where the tokenizers of this scenario write to in the background. */
interface Tokens {
	background: IBackgroundTokenizationStore | null;
}

/** What is open at the end of a line. */
class MarksState implements IState {
	constructor(readonly isInner = false, readonly isString = false, readonly isUnbalanced = false) { }
	clone() { return this; }
	equals(other: IState) {
		return other instanceof MarksState && other.isInner === this.isInner && other.isString === this.isString && other.isUnbalanced === this.isUnbalanced;
	}
}

/**
 * Knows strings between quotes, comments behind a number sign, another language between angle brackets, and brackets
 * that are not balanced between tildes. It also starts a token at each `e`, so inside of words.
 */
function marksTokenizer(tokens: Tokens, outer: number, inner: number): ITokenizationSupport {
	return {
		getInitialState: () => new MarksState(),
		createBackgroundTokenizer: (_, store) => {
			tokens.background = store;
			return { requestTokens: () => { }, reportMismatchingTokens: () => { }, dispose: () => { tokens.background = null; } };
		},
		tokenize: undefined!,
		tokenizeEncoded: (line, _, state) => {
			let { isInner, isString, isUnbalanced } = state as MarksState;
			let isComment = false;
			const metadata = () => (isInner ? inner : outer) | (isComment ? 1 : isString ? 2 : 0) << 8 | (isUnbalanced ? 0 : 1 << 10);
			const result = [0, metadata()];
			for (let i = 0; i < line.length; i++) {
				switch (line[i]) {
					case '"': isString = !isString; break;
					case '#': isComment = true; break;
					case '<': isInner = true; break;
					case '>': isInner = false; break;
					case '~': isUnbalanced = !isUnbalanced; break;
					case 'e': break;
					default: continue;
				}
				result.push(i, metadata());
			}
			return new EncodedTokenizationResult(new Uint32Array(result), [], new MarksState(isInner, isString, isUnbalanced));
		},
	};
}

/** The class names of the brackets in `range` and in the whole text. */
const readColors = (model: TextModel, range: Range) => [model.getDecorationsInRange(range), model.getAllDecorations()].map(decorations =>
	decorations.map(({ id, range, options }) => [id, String(range), options.inlineClassName]));

/** All that `part` tells about the brackets around `range`. */
export function readBrackets(part: IBracketPairsTextModelPart, range: Range, flags: number): unknown {
	const showPair = (pair: BracketPairInfo) => [
		String(pair.range), String(pair.openingBracketRange), pair.closingBracketRange ? String(pair.closingBracketRange) : null,
		pair.nestingLevel, pair.nestingLevelOfEqualBracketType, pair.openingBracketInfo.bracketText, pair.closingBracketInfo?.bracketText ?? null,
	];
	const showFound = (found: IFoundBracket | null) => found && [String(found.range), found.bracketInfo.bracketText];
	const texts = ['{', '}', '(', ')', 'BEGIN', 'end', 'endcase', 'x'];
	const positions = [range.getStartPosition(), ...(range.isEmpty() ? [] : [range.getEndPosition()])];
	return [
		part.getBracketPairsInRange(range).toArray().map(showPair),
		part.getBracketPairsInRangeWithMinIndentation(range).toArray().map(pair => [...showPair(pair), pair.minVisibleColumnIndentation]),
		part.getBracketsInRange(range, (flags & 1) !== 0).toArray().map(bracket => [String(bracket.range), bracket.nestingLevel, bracket.nestingLevelOfEqualBracketType, bracket.isInvalid]),
		...positions.map(position => [
			texts.map(text => part.hasUnmatchedClosingBracketAfter(position, text)),
			texts.map(text => {
				const found = part.findMatchingBracketUp(text, position);
				return found && String(found);
			}),
			showFound(part.findPrevBracket(position)),
			showFound(part.findNextBracket(position)),
			part.findEnclosingBrackets(position)?.map(String) ?? null,
			part.matchBracket(position)?.map(String) ?? null,
		]),
	];
}

/**
 * The guides of brackets with the rule of the port for the last line: a pair that ends below it has its guide there
 * too, as it has when one more line is asked for. Upstream leaves it out; port/notes/model.md has the reasons.
 *
 * This only acts when there is such a pair, in about 1 of 50 inputs, and of 120 of `textModel`. All other lines are upstream's own. A test in
 * guides_text_model_part_test.dart has the rule itself.
 */
export function getLinesBracketGuides(model: TextModel, start: number, end: number, position: Position | null, options: BracketGuideOptions): IndentGuide[][] {
	const result = model.guides.getLinesBracketGuides(start, end, position, options);
	if (end < model.getLineCount()) {
		result[end - start] = model.guides.getLinesBracketGuides(start, end + 1, position, options)[end - start];
	}
	return result;
}

/** All guides in the lines of `range`, a line of which is the active one. */
export function readGuides(model: TextModel, range: Range, flags: number): unknown {
	const { startLineNumber, endLineNumber } = range;
	const active = model.guides.getActiveIndentGuide(1 + (flags >> 3) % model.getLineCount(), startLineNumber, endLineNumber);
	return [
		model.guides.getLinesIndentGuides(startLineNumber, endLineNumber),
		[active.startLineNumber, active.endLineNumber, active.indent],
		...[null, range.getStartPosition(), model.getPositionAt(flags)].map(position => getLinesBracketGuides(model, startLineNumber, endLineNumber, position, {
			includeInactive: (flags & 2) === 0, horizontalGuides: (flags >> 2) % 3, highlightActive: (flags & 16) === 0,
		}).map(line => line.map(guide => [
			guide.visibleColumn, guide.column, guide.className, guide.horizontalLine && [guide.horizontalLine.top, guide.horizontalLine.endColumn],
			guide.forWrappedLinesAfterColumn, guide.forWrappedLinesBeforeOrAtColumn,
		]))),
	];
}

/**
 * Finds nothing in a range that ends before it starts, as the port. Without a tree upstream asks for such a range when
 * the position is behind the last token of its line. It then finds brackets before the position, and can go on for
 * ever; port/notes/model.md has it.
 */
const { findNextBracketInRange } = BracketsUtils;
BracketsUtils.findNextBracketInRange = (regex, lineNumber, lineText, startOffset, endOffset) =>
	endOffset < startOffset ? null : findNextBracketInRange.call(BracketsUtils, regex, lineNumber, lineText, startOffset, endOffset);

/** Gives up its tree for a text with more than `maxLength` characters, which upstream only does for millions. */
class LimitedPart extends BracketPairsTextModelPart {
	constructor(model: TextModel, configurations: TestLanguageConfigurationService, maxLength: number) {
		super(model, configurations);
		Object.defineProperty(this, 'canBuildAST', { get: () => model.getValueLength() <= maxLength });
	}
}

export function textModelBrackets(input: Input): unknown {
	const log: unknown[] = [];
	const store = new DisposableStore();
	const previous = errorHandler.getUnexpectedErrorHandler();
	errorHandler.setUnexpectedErrorHandler(() => log.push('unexpected'));
	try {
		const configurations = store.add(new TestLanguageConfigurationService());
		const registrations = input.configurations.map((configuration, i) => {
			const registration = store.add(new MutableDisposable<IDisposable>());
			registration.value = configurations.register(`l${i}`, toConfiguration(configuration));
			return registration;
		});
		const tokens: Tokens = { background: null };
		for (const i of [0, 1]) {
			store.add(TokenizationRegistry.register(`l${i}`, marksTokenizer(tokens, i, 1 - i)));
		}
		const languageService = {
			languageIdCodec: { encodeLanguageId: (id: string) => Number(id.substring(1)) || 0, decodeLanguageId: (id: number) => `l${id}` },
			requestRichLanguageFeatures: () => { },
		} as unknown as ILanguageService;
		const instantiationService = {
			createInstance: (constructor: any, ...args: unknown[]) =>
				new constructor(...args, languageService, configurations, instantiationService, { supportsLanguage: () => false }),
		} as unknown as IInstantiationService;
		const model = store.add(new TextModel(input.text, `l${input.language}`, {
			tabSize: input.tabSize,
			indentSize: input.indentSize,
			insertSpaces: true,
			detectIndentation: false,
			trimAutoWhitespace: false,
			defaultEOL: 1,
			isForSimpleWidget: false,
			largeFileOptimizations: true,
			bracketPairColorizationOptions: { enabled: input.colorized, independentColorPoolPerBracketType: input.independent },
		}, null, new UndoRedoService({} as any, {} as any), languageService, configurations, instantiationService));
		followOptions(model);
		const limited = store.add(new LimitedPart(model, configurations, input.maxLength));
		store.add(model.bracketPairs.onDidChange(() => log.push('changed')));
		store.add(limited.onDidChange(() => log.push('limited changed')));
		store.add(model.onDidChangeDecorations(() => log.push('decorations')));
		store.add(model.onDidChangeContent(event => limited.handleDidChangeContent(event)));
		// Only after the operation, because the part must know of an edit before it reads the tokens.
		const tokenEvents: IModelTokensChangedEvent[] = [];
		store.add(model.onDidChangeTokens(event => tokenEvents.push(event)));
		store.add(model.onDidChangeOptions(event => limited.handleDidChangeOptions(event)));
		store.add(model.onDidChangeLanguage(event => limited.handleDidChangeLanguage(event)));
		store.add(configurations.onDidChange(event => limited.handleLanguageConfigurationServiceChange(event)));

		for (const { kind, offsets, texts, flags, configuration } of input.operations) {
			const length = model.getValueLength();
			const positions = offsets.map(offset => offset % (length + 1)).sort((a, b) => a - b);
			const rangeOf = (start: number, end: number) => Range.fromPositions(model.getPositionAt(start), model.getPositionAt(end));
			const line = 1 + flags % model.getLineCount();
			let result: unknown = null;
			switch (kind) {
				case 0:
				case 1:
				case 2:
				case 3:
				case 4:
				case 5:
				case 6: {
					const edits = [];
					for (let i = 0; i + 1 < positions.length; i += 2) {
						edits.push({ range: rangeOf(positions[i], positions[i + 1]), text: texts[(i / 2) % texts.length] });
					}
					try {
						model.pushEditOperations(null, edits, () => null);
					} catch {
						// Two of them start in one pair of surrogates.
						result = 'threw';
					}
					break;
				}
				case 24:
				case 25: {
					// Puts pairs around the text, more than the parser nests at once.
					const [open, close] = flags % 2 === 0 ? ['(', ')'] : ['{', '}'];
					const count = 60 + (flags >> 1);
					model.pushEditOperations(null, [
						{ range: new Range(1, 1, 1, 1), text: open.repeat(count) },
						{ range: Range.fromPositions(model.getFullModelRange().getEndPosition()), text: close.repeat(count) },
					], () => null);
					break;
				}
				case 7: model.undo(); break;
				case 8: model.setValue(texts.join('')); break;
				case 9: model.setLanguage(`l${flags % 3}`); break;
				case 10:
					model.updateOptions({
						tabSize: 1 + (flags & 3), indentSize: 1 + (flags >> 2 & 3),
						bracketColorizationOptions: { enabled: (flags & 96) !== 0, independentColorPoolPerBracketType: (flags & 16) !== 0 },
					});
					break;
				case 11: {
					const i = flags % 3;
					registrations[i].value = flags & 64 ? undefined : configurations.register(`l${i}`, toConfiguration(configuration));
					break;
				}
				case 12:
				case 13: model.tokenization.forceTokenization(line); break;
				case 14:
				case 15:
					model.tokenization.forceTokenization(model.getLineCount());
					tokens.background?.backgroundTokenizationFinished();
					limited.handleDidChangeBackgroundTokenizationState();
					break;
				default: {
					const range = positions.length < 2 ? model.getFullModelRange() : rangeOf(positions[0], positions[positions.length - 1]);
					result = [readBrackets(model.bracketPairs, range, flags), readBrackets(limited, range, flags), readColors(model, range), readGuides(model, range, flags)];
				}
			}
			tokenEvents.splice(0).forEach(event => limited.handleDidChangeTokens(event));
			log.push([kind, result]);
		}
		const range = model.getFullModelRange();
		log.push(readBrackets(model.bracketPairs, range, 0), readBrackets(limited, range, 0), readColors(model, range), readGuides(model, range, 0));
		return log;
	} finally {
		store.dispose();
		errorHandler.setUnexpectedErrorHandler(previous);
	}
}
