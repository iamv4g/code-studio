import { ILanguageIdCodec } from '../../upstream/src/vs/editor/common/languages.js';
import { ResolvedLanguageConfiguration } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { AstNode } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/ast.js';
import { TextEditInfo } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/beforeEditPositionMapper.js';
import { LanguageAgnosticBracketTokens } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/brackets.js';
import { Length, lengthGetLineCount, lengthZero, toLength } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/length.js';
import { parseDocument } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/parser.js';
import { DenseKeyProvider } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/smallImmutableSet.js';
import { ITokenizerSource, TextBufferTokenizer, Token, Tokenizer } from '../../upstream/src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/tokenizer.js';
import { LineTokens } from '../../upstream/src/vs/editor/common/tokens/lineTokens.js';
import { check, keep, measure } from './measure.js';

const codec: ILanguageIdCodec = {
	encodeLanguageId: languageId => Number(languageId.substring(1)),
	decodeLanguageId: languageId => `l${languageId}`,
};

function createSource(lines: LineTokens[]): ITokenizerSource {
	return {
		getValue: () => lines.map(line => line.getLineContent()).join('\n'),
		getLineCount: () => lines.length,
		getLineLength: lineNumber => lines[lineNumber - 1].getTextLength(),
		tokenization: { getLineTokens: lineNumber => lines[lineNumber - 1] },
	};
}

class TokenList implements Tokenizer {
	private next = 0;

	constructor(private readonly tokens: Token[]) { }

	get offset(): Length { return lengthZero; }

	read(): Token | null { return this.next < this.tokens.length ? this.tokens[this.next++] : null; }

	peek(): Token | null { return this.next < this.tokens.length ? this.tokens[this.next] : null; }

	skip(): void { throw new Error('skip'); }

	getText(): string { throw new Error('getText'); }
}

const createLine = (text: string) => LineTokens.createFromTextAndMetadata(
	text.split(' ').map(part => ({ text: `${part} `, metadata: 1 << 10 })), codec);

function lineAt(i: number): string {
	switch (i % 10) {
		case 0: return `function name${i}(first, second) {`;
		case 1: return `  for (const item of list[${i}]) {`;
		case 8: return '  }';
		case 9: return '}';
		default: return '    call(item, [first, (second)]);';
	}
}

const countNodes = (node: AstNode): number => node.children.reduce((sum, child) => sum + countNodes(child), 1);

function measureLines(lines: number): void {
	const configuration = new ResolvedLanguageConfiguration('l0', { brackets: [['{', '}'], ['[', ']'], ['(', ')']] });
	const brackets = new LanguageAgnosticBracketTokens(new DenseKeyProvider<string>(), () => configuration);
	const all = Array.from({ length: lines }, (_, i) => createLine(lineAt(i)));
	const source = createSource(all);
	const middle = lines / 2 + 4;
	const typedSource = createSource(all.map((line, i) => i === middle ? createLine(`x${lineAt(middle)}`) : line));
	const tokenize = (source: ITokenizerSource) => new TextBufferTokenizer(source, brackets);
	const tokens: Token[] = [];
	const tokenizer = tokenize(source);
	for (let token = tokenizer.read(); token; token = tokenizer.read()) {
		tokens.push(token);
	}

	let sum = 0;
	measure(`${lines} lines: read the tokens`, tokens.length, () => {
		const tokenizer = tokenize(source);
		while (tokenizer.read()) {
			sum++;
		}
	});
	measure(`${lines} lines: parse tokens`, tokens.length, () => {
		sum += parseDocument(new TokenList(tokens), [], undefined, false).childrenLength;
	});
	const typed = [new TextEditInfo(toLength(middle, 0), toLength(middle, 0), toLength(0, 1))];
	const deleted = [new TextEditInfo(toLength(middle, 0), toLength(middle, 1), lengthZero)];
	let tree = parseDocument(tokenize(source), [], undefined, false);
	measure(`${lines} lines: parse after typing`, 2, () => {
		tree = parseDocument(tokenize(typedSource), typed, tree, false);
		tree = parseDocument(tokenize(source), deleted, tree, false);
	});
	keep(sum);
	check(`${lines} lines`, `${tokens.length} ${countNodes(tree)} ${lengthGetLineCount(tree.length)}`);
}

measureLines(100);
measureLines(10000);
