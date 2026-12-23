import { Color, RGBA } from '../../upstream/src/vs/base/common/color.js';
import { Emitter } from '../../upstream/src/vs/base/common/event.js';
import { IDisposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { EditorAutoIndentStrategy } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { DEFAULT_WORD_REGEXP } from '../../upstream/src/vs/editor/common/core/wordHelper.js';
import { ILanguageService } from '../../upstream/src/vs/editor/common/languages/language.js';
import { CharacterPair, LanguageConfiguration } from '../../upstream/src/vs/editor/common/languages/languageConfiguration.js';
import { getIndentationAtPosition, LanguageConfigurationService, ResolvedLanguageConfiguration } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { EditorModesRegistry } from '../../upstream/src/vs/editor/common/languages/modesRegistry.js';
import { nullTokenize, nullTokenizeEncoded, NullState } from '../../upstream/src/vs/editor/common/languages/nullTokenize.js';
import { ITextModel } from '../../upstream/src/vs/editor/common/model.js';
import { TokenizationRegistry } from '../../upstream/src/vs/editor/common/tokenizationRegistry.js';
import { IConfigurationChangeEvent, IConfigurationService } from '../../upstream/src/vs/platform/configuration/common/configuration.js';

const languages = ['plaintext', 'a', 'b', 'c'];

interface Configuration {
	comments: [string | null, boolean, CharacterPair | null] | null;
	brackets: CharacterPair[] | null;
	wordPattern: string | null;
	indentationRules: [string, string] | null;
	onEnterRules: [string, number][] | null;
	autoClosingPairs: CharacterPair[] | null;
	surroundingPairs: CharacterPair[] | null;
	autoCloseBefore: string | null;
	offSide: boolean | null;
	colorizedBracketPairs: CharacterPair[] | null;
	docComment: [string, string] | null;
}

type Step =
	| ['register', string, Configuration, number | null]
	| ['dispose', number]
	| ['set', string, string, unknown]
	| ['change', string[], [string, string[]][]];

function toConfiguration(raw: Configuration): LanguageConfiguration {
	const toPair = ([open, close]: CharacterPair) => ({ open, close });
	const result: LanguageConfiguration = {
		brackets: raw.brackets ?? undefined,
		wordPattern: raw.wordPattern === null ? undefined : new RegExp(raw.wordPattern),
		onEnterRules: raw.onEnterRules?.map(([before, indentAction]) => ({ beforeText: new RegExp(before), action: { indentAction } })),
		autoClosingPairs: raw.autoClosingPairs?.map(toPair),
		surroundingPairs: raw.surroundingPairs?.map(toPair),
		autoCloseBefore: raw.autoCloseBefore ?? undefined,
		folding: raw.offSide === null ? undefined : { offSide: raw.offSide },
		colorizedBracketPairs: raw.colorizedBracketPairs ?? undefined,
		__electricCharacterSupport: raw.docComment ? { docComment: { open: raw.docComment[0], close: raw.docComment[1] } } : undefined,
	};
	if (raw.comments) {
		const [comment, noIndent, blockComment] = raw.comments;
		result.comments = { lineComment: comment === null ? undefined : { comment, noIndent }, blockComment };
	}
	if (raw.indentationRules) {
		const [increase, decrease] = raw.indentationRules;
		result.indentationRules = { increaseIndentPattern: new RegExp(increase), decreaseIndentPattern: new RegExp(decrease) };
	}
	return result;
}

function describe(config: ResolvedLanguageConfiguration, enter: string): unknown[] {
	const { comments, bracketsNew } = config;
	const opening = [...bracketsNew.openingBrackets];
	return [
		config.languageId,
		comments && [comments.lineCommentToken ?? null, comments.lineCommentNoIndent ?? false, comments.blockCommentStartToken ?? null, comments.blockCommentEndToken ?? null],
		config.wordDefinition === DEFAULT_WORD_REGEXP ? null : config.wordDefinition.source,
		config.indentationRules?.increaseIndentPattern.source ?? null,
		config.indentRulesSupport?.getIndentMetadata(enter) ?? null,
		config.foldingRules.offSide ?? false,
		opening.map(bracket => bracket.bracketText),
		[...bracketsNew.closingBrackets].map(bracket => [
			bracket.bracketText,
			...bracket.getOpeningBrackets().map(opening => opening.bracketText),
			...opening.map(opening => bracket.closesColorized(opening)),
		]),
		config.brackets?.brackets.map(bracket => [bracket.open, bracket.close]) ?? null,
		config.electricCharacter!.getElectricCharacters(),
		config.onEnter(EditorAutoIndentStrategy.Full, '', enter, '}')?.indentAction ?? null,
		[...config.getAutoClosingPairs().autoClosingPairsOpenByEnd.keys()],
		config.getSurroundingPairs().map(({ open, close }) => [open, close]),
		config.getAutoCloseBeforeSet(true),
		config.getAutoCloseBeforeSet(false),
	];
}

export function languageRegistry(input: { registered: string[]; steps: Step[]; enter: string; line: string; column: number }): unknown {
	const settings = new Map<string, unknown>();
	const onDidChange = new Emitter<IConfigurationChangeEvent>();
	const service = new LanguageConfigurationService(
		{
			onDidChangeConfiguration: onDidChange.event,
			getValue: (section: string, { overrideIdentifier }: { overrideIdentifier: string }) => settings.get(`${section} ${overrideIdentifier}`),
		} as unknown as IConfigurationService,
		{ isRegisteredLanguageId: (languageId: string) => input.registered.includes(languageId) } as unknown as ILanguageService,
	);
	const result: unknown[] = [];
	service.onDidChange(event => result.push([
		event.languageId ?? null,
		...languages.map(language => event.affects(language)),
		...languages.map(language => describe(service.getLanguageConfiguration(language), input.enter)),
	]));
	const registrations: IDisposable[] = [];
	const describeAll = () => {
		for (const language of [...languages, 'unknown']) {
			const config = service.getLanguageConfiguration(language);
			result.push([describe(config, input.enter), config === service.getLanguageConfiguration(language)]);
		}
	};

	describeAll();
	for (const step of input.steps) {
		switch (step[0]) {
			case 'register':
				registrations.push(service.register(step[1], toConfiguration(step[2]), step[3] ?? undefined));
				break;
			case 'dispose':
				registrations[step[1]]?.dispose();
				break;
			case 'set':
				settings.set(`${step[1]} ${step[2]}`, step[3]);
				break;
			case 'change':
				onDidChange.fire({ change: { keys: step[1], overrides: step[2] } } as unknown as IConfigurationChangeEvent);
				break;
		}
		describeAll();
	}
	const last = service.getLanguageConfiguration('a');
	service.dispose();
	onDidChange.fire({ change: { keys: ['editor.language.brackets'], overrides: [] } } as unknown as IConfigurationChangeEvent);

	return [
		result,
		last === service.getLanguageConfiguration('a'),
		getIndentationAtPosition({ getLineContent: () => input.line } as unknown as ITextModel, 1, input.column),
	];
}

export function tokenizationRegistry(input: [number, string, number][]): unknown {
	const registry = new TokenizationRegistry<number[]>();
	const modes = new EditorModesRegistry();
	const result: unknown[] = [];
	registry.onDidChange(event => result.push([
		event.changedLanguages,
		event.changedColorMap,
		...languages.map(language => registry.get(language)?.[0] ?? null),
		registry.getColorMap()?.length ?? null,
	]));
	modes.onDidChangeLanguages(() => result.push(modes.getLanguages().map(language => language.id)));
	const supports = [[0], [1], [2], [3]];
	const registrations: IDisposable[] = [];

	for (const [kind, language, number] of input) {
		switch (kind) {
			case 0:
			case 1:
				registrations.push(registry.register(language, supports[number]));
				break;
			case 2:
				registrations[number]?.dispose();
				break;
			case 3:
				registrations.push(registry.registerFactory(language, { get tokenizationSupport(): Promise<null> { throw new Error(); } }));
				break;
			case 4:
				registry.setColorMap(Array.from({ length: number }, (_, i) => new Color(new RGBA(i, 0, 0))));
				break;
			case 5:
				registrations.push(modes.registerLanguage({ id: language, aliases: [`${number}`] }));
				break;
			default:
				registry.handleChange([language]);
		}
		result.push([
			...languages.flatMap(language => [registry.get(language)?.[0] ?? null, registry.isResolved(language)]),
			registry.getColorMap()?.length ?? null,
			registry.getDefaultBackground()?.rgba.r ?? null,
			...modes.getLanguages().map(language => language.id),
		]);
	}

	const tokens = nullTokenize('a', NullState);
	const encoded = nullTokenizeEncoded(input.length, null);
	return [
		result,
		`[${tokens.tokens.join(', ')}]`,
		tokens.tokens[0].language,
		[...encoded.tokens],
		encoded.fontInfo.length,
		encoded.endState === NullState,
		NullState.equals(NullState.clone()),
	];
}
