import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { ILanguageIdCodec } from '../../upstream/src/vs/editor/common/languages.js';
import { AutoClosingPairs, CharacterPair, IAutoClosingPair, LanguageConfiguration, StandardAutoClosingPairConditional } from '../../upstream/src/vs/editor/common/languages/languageConfiguration.js';
import { ILanguageConfigurationService } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { createScopedLineTokens, getWordAtColumn } from '../../upstream/src/vs/editor/common/languages/supports.js';
import { CharacterPairSupport } from '../../upstream/src/vs/editor/common/languages/supports/characterPair.js';
import { BracketElectricCharacterSupport } from '../../upstream/src/vs/editor/common/languages/supports/electricCharacter.js';
import { IndentRulesSupport } from '../../upstream/src/vs/editor/common/languages/supports/indentRules.js';
import { LanguageBracketsConfiguration } from '../../upstream/src/vs/editor/common/languages/supports/languageBracketsConfiguration.js';
import { OnEnterSupport } from '../../upstream/src/vs/editor/common/languages/supports/onEnter.js';
import { BracketsUtils, RichEditBrackets } from '../../upstream/src/vs/editor/common/languages/supports/richEditBrackets.js';
import { LineTokens } from '../../upstream/src/vs/editor/common/tokens/lineTokens.js';

const allBrackets = [
	'{', '}', '(', ')', '[', ']', '<', '>', '${', '/*', '*/', '|',
	'if', 'end if', 'END', 'end', 'begin', 'do', '\\left(', '0', 'a', 'é', '😀',
];

const codec: ILanguageIdCodec = {
	encodeLanguageId: languageId => Number(languageId.substring(1)),
	decodeLanguageId: languageId => `l${languageId}`,
};

/** Gives each language a word definition of its own. */
const languageConfigurationService = {
	getLanguageConfiguration: (languageId: string) => ({ getWordDefinition: () => new RegExp(languageId === 'l0' ? '[a-z]+' : '[^ ]+', 'g') }),
} as unknown as ILanguageConfigurationService;

const pattern = (source: string | null) => source === null ? undefined : new RegExp(source);

function describePair(pair: IAutoClosingPair): unknown[] {
	return pair instanceof StandardAutoClosingPairConditional
		? [pair.open, pair.close, [0, 1, 2, 3].map(type => pair.isOK(type)), pair.findNeutralCharacter()]
		: [pair.open, pair.close];
}

interface SupportsInput {
	brackets: CharacterPair[] | null;
	closingPairs: [string, string, string[], string | null][] | null;
	surroundingPairs: CharacterPair[] | null;
	autoCloseBefore: string | null;
	docComment: [string, string | null] | null;
	enterRules: [string, string | null, string | null, number, number][];
	indentRules: [string, string, string | null, string | null];
	tokens: [string, number][];
	character: string;
	before: string;
	after: string;
	previous: string;
	column: number;
}

export function languageSupports(input: SupportsInput): unknown {
	const { before, after, previous, column } = input;
	const brackets = input.brackets ?? undefined;
	const config: LanguageConfiguration = {
		brackets,
		autoClosingPairs: input.closingPairs?.map(([open, close, notIn, beforeText]) => ({ open, close, notIn, beforeText: pattern(beforeText) })),
		surroundingPairs: input.surroundingPairs?.map(([open, close]) => ({ open, close })),
		autoCloseBefore: input.autoCloseBefore ?? undefined,
		__electricCharacterSupport: input.docComment ? { docComment: { open: input.docComment[0], close: input.docComment[1] ?? undefined } } : undefined,
	};
	const characterPairs = new CharacterPairSupport(config);
	const pairs = characterPairs.getAutoClosingPairs();
	const byEnd = new AutoClosingPairs(pairs);
	const groups = (map: Map<string, StandardAutoClosingPairConditional[]>) => [...map].map(([key, value]) => [key, value.map(pair => pairs.indexOf(pair))]);

	const [increase, decrease, next, ignore] = input.indentRules;
	const indentRules = new IndentRulesSupport({
		increaseIndentPattern: pattern(increase)!,
		decreaseIndentPattern: pattern(decrease)!,
		indentNextLinePattern: pattern(next),
		unIndentedLinePattern: pattern(ignore),
	});
	const onEnter = new OnEnterSupport({
		brackets,
		onEnterRules: input.enterRules.map(([beforeText, afterText, previousLineText, indentAction, removeText]) => ({
			beforeText: pattern(beforeText)!,
			afterText: pattern(afterText),
			previousLineText: pattern(previousLineText),
			action: { indentAction, appendText: 'x', removeText },
		})),
	});
	const line = LineTokens.createFromTextAndMetadata(input.tokens.map(([text, metadata]) => ({ text, metadata })), codec);
	const electric = new BracketElectricCharacterSupport(brackets ? new RichEditBrackets('l0', brackets) : null);

	return [
		pairs.map(describePair),
		characterPairs.getSurroundingPairs().map(describePair),
		characterPairs.getAutoCloseBeforeSet(true),
		characterPairs.getAutoCloseBeforeSet(false),
		pairs.map(pair => pair.shouldAutoCloseBefore(before)),
		groups(byEnd.autoClosingPairsOpenByStart),
		groups(byEnd.autoClosingPairsOpenByEnd),
		groups(byEnd.autoClosingPairsCloseByStart),
		groups(byEnd.autoClosingPairsCloseByEnd),
		groups(byEnd.autoClosingPairsCloseSingleChar),
		...[before, after, previous].map(text => indentRules.getIndentMetadata(text)),
		...[0, 1, 2, 3, 4].map(strategy => {
			const action = onEnter.onEnter(strategy, previous, before, after);
			return action && [action.indentAction, action.appendText ?? '', action.removeText ?? 0];
		}),
		electric.getElectricCharacters(),
		...Array.from({ length: line.getTextLength() + 1 }, (_, offset) => {
			const scope = createScopedLineTokens(line, offset);
			const word = getWordAtColumn(new Position(1, offset + 1).column, column, offset => createScopedLineTokens(line, offset).getWordScope(languageConfigurationService));
			const view = scope.toIViewLineTokens();
			return [
				scope.languageId,
				scope.firstCharOffset,
				scope.getLineContent(),
				// A line without tokens has no end upstream.
				line.getCount() === 0 ? line.getTextLength() : scope.getLineLength(),
				scope.getTokenCount(),
				scope.findTokenIndexAtOffset(offset),
				scope.getActualLineContentBefore(offset),
				view.getCount(),
				view.getLineContent(),
				word && [word.word, word.startColumn, word.endColumn],
				pairs.map(pair => pair.shouldAutoClose(scope, column)),
				electric.onElectricCharacter(input.character, scope, column)?.matchOpenBracket ?? null,
			];
		}),
	];
}

/** The pattern as it was given: `source` escapes each `/`. */
const source = (regExp: RegExp) => regExp.source.replaceAll('\\/', '/');

export function languageBrackets({ brackets: pairs, colorized, text }: { brackets: CharacterPair[] | null; colorized: CharacterPair[] | null; text: string }): unknown {
	const config = new LanguageBracketsConfiguration('l0', { brackets: pairs ?? undefined, colorizedBracketPairs: colorized ?? undefined });
	const brackets = new RichEditBrackets('l0', pairs ?? []);
	const show = (range: Range | null) => range && range.toString();
	const step = 2 + (text.length >> 4);
	return [
		brackets.maxBracketLength,
		brackets.brackets.map(bracket => [bracket.languageId, bracket.index, bracket.open, bracket.close, allBrackets.map(text => bracket.isOpen(text)), allBrackets.map(text => bracket.isClose(text))]),
		...allBrackets.map(text => [brackets.textIsBracket[text]?.index ?? null, brackets.textIsOpenBracket[text] ?? null]),
		...[brackets, ...brackets.brackets].map(({ forwardRegex, reversedRegex }) => {
			const result: unknown[] = [source(forwardRegex)];
			for (let start = 0; start <= text.length; start += step) {
				for (let end = start; end <= text.length + 1; end += step + 1) {
					result.push(
						show(BracketsUtils.findNextBracketInRange(forwardRegex, 2, text, start, end)),
						show(BracketsUtils.findPrevBracketInRange(reversedRegex, 2, text, start, end)),
					);
				}
			}
			return result;
		}),
		config.openingBrackets.map(opening => [opening.bracketText, opening.languageId, [...opening.openedBrackets].map(close => close.bracketText)]),
		config.closingBrackets.map(closing => [
			closing.bracketText,
			closing.getOpeningBrackets().map(open => open.bracketText),
			...config.openingBrackets.map(opening => [closing.closes(opening), closing.closesColorized(opening)]),
		]),
		...allBrackets.map(text => {
			const kind = config.getBracketInfo(text);
			return kind ? kind.isOpeningBracket ? 'open' : 'close' : null;
		}),
		source(config.getBracketRegExp()),
	];
}
