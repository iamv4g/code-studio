import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { check, isWanted, keep, measure } from './measure.js';

/** The same as in `regex_scanner.dart`: expressions as a grammar has them. */
const patterns = [
	'\\s*+(//).*$',
	'/\\*',
	'\\*/',
	'\\b(?:if|else|for|while|do|switch|case|default|break|continue|return|throw|try|catch|finally)\\b',
	'(?<![\\w$.])(?:var|let|const|final|static|public|private|abstract|async|await|new|import|export)(?![\\w$])',
	'\\b(class|interface|enum|extends|implements)\\s+([A-Za-z_$][\\w$]*)',
	'(?<!\\.)\\b(?:true|false|null|undefined|this|super)\\b',
	'\\b0[xX]\\h[\\h_]*\\b',
	'(?<![\\w$])(?:\\d[\\d_]*)(?:\\.\\d+)?(?:[eE][+-]?\\d+)?\\b',
	'"(?:[^"\\\\\\n]|\\\\.)*+"',
	'\'(?:[^\'\\\\\\n]|\\\\.)*+\'',
	'`',
	'\\$\\{',
	'(?<=[=(,\\[!&|?:]|^|return)\\s*(/)(?![/*])(?=(?:[^/\\\\\\[\\n]|\\\\.|\\[(?:[^\\]\\\\\\n]|\\\\.)*\\])+/[gimsuy]*)',
	'([A-Za-z_$][\\w$]*)\\s*(?=\\()',
	'(\\.)\\s*([A-Za-z_$][\\w$]*)(?!\\s*\\()',
	'\\b[A-Z][\\w$]*\\b(?=\\s*[<\\s])',
	'(?=(?:async\\s+)?(?:\\((?:[^()]|\\([^()]*\\))*\\)|[A-Za-z_$][\\w$]*)\\s*=>)',
	'=>',
	'===?|!==?|<=|>=|&&|\\|\\||\\?\\?',
	'[-+*/%&|^~<>=!?]',
	'@[A-Za-z_$][\\w$]*',
	'[{}()\\[\\]]',
	'[;,:]',
	'\\b[A-Za-z_$][\\w$]*\\b',
];

/** Lines of code, the same as in `regex_scanner.dart`. */
const lines = [
	'import { value } from \'./some/module.js\';',
	'',
	'/** What a line of comment says, with some words. */',
	'export class Example extends Base {',
	'  private readonly items = new Map<string, number>();',
	'  constructor(name, size = 0x1f, factor = 1.5e3) {',
	'    super(name);',
	'    this.size = size * factor; // the size in all units',
	'    for (let i = 0; i < size; i++) {',
	'      if (this.items.has(name) && i !== 12) continue;',
	'      this.items.set(`${name}`, i ?? 1000);',
	'    }',
	'  }',
	'  @override',
	'  find(text) {',
	'    const match = /^[a-z]+\\/(\\d+)$/.exec(text.trim());',
	'    return match === null ? undefined : other(match[1], "found: \\"it\\"", \'one\');',
	'  }',
	'  every = async (first, second) => await first.map((item) => item.value + second.länge);',
	'                    deepIndentation.of(a.chain).that.goes.on(and, on);',
	'}',
];

const require = createRequire(import.meta.url);
const { loadWASM, createOnigScanner, createOnigString } = require('vscode-oniguruma');
const wasm = readFileSync(require.resolve('vscode-oniguruma/release/onig.wasm'));
await loadWASM(wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.length));

/** Finds one match after the other in `text`, as `vscode-textmate` does. */
function tokens(scanner: any, text: string): number {
	const line = createOnigString(text);
	let sum = 0;
	let at = 0;
	while (at < text.length) {
		const match = scanner.findNextMatchSync(line, at, 0);
		if (!match) { break; }
		const { start, end } = match.captureIndices[0];
		sum = (sum * 31 + match.index * 7 + start + end) % 1000003;
		at = end > at ? end : at + 1;
	}
	line.dispose();
	return sum;
}

const scanner = createOnigScanner(patterns);
const texts = lines.map(line => `${line}\n`);
const long = lines.join(' ');
let sum = 0;
for (const text of texts) {
	sum = (sum * 31 + tokens(scanner, text)) % 1000003;
}
check('lines', sum);
check('a long line', tokens(scanner, long.repeat(10)));

measure('lines: all matches of one', texts.length, () => {
	for (const text of texts) {
		sum += tokens(scanner, text) & 1;
	}
});
for (const count of [1, 10, 100]) {
	if (!isWanted('long')) { break; }
	const text = long.repeat(count);
	measure(`long: all matches in 1000 of ${text.length} characters`, Math.trunc(text.length / 1000), () => {
		sum += tokens(scanner, text) & 1;
	});
}
measure('new: a scanner with its first line', 1, () => {
	const scanner = createOnigScanner(patterns);
	sum += tokens(scanner, texts[8]) & 1;
	scanner.dispose();
});
measure('new: a scanner with all lines', 1, () => {
	const scanner = createOnigScanner(patterns);
	for (const text of texts) {
		sum += tokens(scanner, text) & 1;
	}
	scanner.dispose();
});
keep(sum);
