import { ILanguageIdCodec } from '../../upstream/src/vs/editor/common/languages.js';
import { CharacterPair } from '../../upstream/src/vs/editor/common/languages/languageConfiguration.js';
import { ResolvedLanguageConfiguration } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { AstNode, AstNodeKind, BracketAstNode } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/ast.js';
import { TextEditInfo } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/beforeEditPositionMapper.js';
import { LanguageAgnosticBracketTokens } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/brackets.js';
import { Length, lengthGetLineCount, lengthToObj, toLength } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/length.js';
import { parseDocument } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/parser.js';
import { DenseKeyProvider, identityKeyProvider, SmallImmutableSet } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/smallImmutableSet.js';
import { FastTokenizer, ITokenizerSource, TextBufferTokenizer, Token, Tokenizer, TokenKind } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/tokenizer.js';
import { LineTokens } from '../../upstream/src/vs/editor/common/tokens/lineTokens.js';

type Pair = [number, number];

const texts = [
	'{', '}', '[', ']', '(', ')', '<', '>', ' ', 'a', '_', '  ', 'x', '.',
	'begin', 'end', 'End', 'END', 'if', 'case', 'casez', 'endcase', 'do',
	'\\left(', '\\right)', '\\right.', '$', 'é', 'è', '😀', 'begi', 'n',
	'{{', '}}', '/', '*', '/>',
];

const codec: ILanguageIdCodec = {
	encodeLanguageId: languageId => Number(languageId.substring(1)),
	decodeLanguageId: languageId => `l${languageId}`,
};

const show = (length: Length): Pair => [lengthGetLineCount(length), lengthToObj(length).columnCount];

const ids = (set: SmallImmutableSet<number>) => Array.from({ length: 40 }, (_, id) => id).filter(id => set.has(id, identityKeyProvider));

function describeToken(token: Token | null | undefined): unknown {
	if (!token) {
		return null;
	}
	return token.kind === TokenKind.Text
		? [0, show(token.length)]
		: [token.kind, show(token.length), token.bracketId, ids(token.bracketIds), (token.astNode as BracketAstNode).text];
}

function describe(node: AstNode): unknown {
	return [
		node.kind === AstNodeKind.Bracket ? node.text : node.kind,
		node.listHeight,
		show(node.length),
		ids(node.missingOpeningBracketIds),
		node.children.map(describe),
	];
}

/** Without `peek`, `read` returns a token that was peeked again and again. */
function readAll(tokenizer: Tokenizer): unknown[] {
	const result: unknown[] = [];
	while (tokenizer.peek()) {
		result.push(describeToken(tokenizer.read()));
	}
	return result;
}

export function bracketParser(input: { brackets: CharacterPair[][]; documents: [string, number][][][]; edits: [Pair, Pair, Pair][][] }): unknown {
	const configurations = input.brackets.map(brackets => new ResolvedLanguageConfiguration('l', { brackets }));
	const documents = input.documents.map(document => {
		const lines = document.map(line => LineTokens.createFromTextAndMetadata(line.map(([text, metadata]) => ({ text, metadata })), codec));
		return {
			getValue: () => lines.map(line => line.getLineContent()).join('\n'),
			getLineCount: () => lines.length,
			getLineLength: lineNumber => lines[lineNumber - 1].getTextLength(),
			tokenization: { getLineTokens: lineNumber => lines[lineNumber - 1] },
		} satisfies ITokenizerSource;
	});

	const brackets = new LanguageAgnosticBracketTokens(new DenseKeyProvider<string>(), languageId => configurations[Number(languageId.substring(1))]);
	const single = brackets.getSingleLanguageBracketTokens('l0');
	const tokenize = (source: ITokenizerSource) => new TextBufferTokenizer(source, brackets);

	let tree = parseDocument(tokenize(documents[0]), [], undefined, false);
	const trees = [describe(tree)];
	input.edits.forEach((changes, i) => {
		const edits = changes.map(([start, end, length]) => new TextEditInfo(toLength(...start), toLength(...end), toLength(...length)));
		tree = parseDocument(tokenize(documents[i + 1]), edits, tree, false);
		trees.push(describe(tree));
	});

	const canBeFast = input.brackets[0].every(([, close]) => close !== 'END');
	const text = documents[0].getValue();

	return [
		single.isEmpty,
		// See linesWithoutBrackets.ts for the expression without brackets.
		single.isEmpty ? null : single.getRegExpStr()!.replaceAll('\\$', '$').replaceAll('\\{', '{'),
		brackets.didLanguageChange('l1'),
		...texts.map(text => describeToken(brackets.getToken(text, 'l1'))),
		brackets.didLanguageChange('l1'),
		...Array.from({ length: 8 }, (_, id) => single.findClosingTokenText(SmallImmutableSet.getEmpty<number>().add(id, identityKeyProvider)) ?? null),
		...documents.map(document => readAll(tokenize(document))),
		trees,
		describe(parseDocument(tokenize(documents[documents.length - 1]), [], undefined, true)),
		...(canBeFast ? [
			readAll(new FastTokenizer(text, single)),
			describe(parseDocument(new FastTokenizer(text, single), [], undefined, false)),
		] : []),
	];
}
