import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const path = require.resolve('vscode-oniguruma');
const wasm = readFileSync(require.resolve('vscode-oniguruma/release/onig.wasm'));

/**
 * What `vscode-oniguruma` does with one expression. It does not say when it takes
 * none: the check for that is behind a use of the result, and the compiler has
 * left it out. The text of the error is in the memory, though.
 */
class Scanners {
	private constructor(private readonly module: any, private readonly memory: any) { }

	/** A new one, also after an error in the wasm, which leaves it unusable. */
	static async load(): Promise<Scanners> {
		delete require.cache[path];
		const module = require(path);
		await module.loadWASM(wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.length));
		const scanner = module.createOnigScanner(['a']);
		const result = new Scanners(module, scanner._onigBinding);
		scanner.dispose();
		return result;
	}

	/** A text for several searches. */
	line(text: string): any {
		return this.module.createOnigString(text);
	}

	/** For several expressions, which all have to be valid. */
	createAll(patterns: string[]): any {
		return this.module.createOnigScanner(patterns);
	}

	/** Undefined if the expression is not valid. */
	create(pattern: string): any {
		const error = this.memory._getLastOnigError();
		this.memory.HEAPU8[error] = 0;
		const scanner = this.module.createOnigScanner([pattern]);
		const message = this.memory.UTF8ToString(this.memory._getLastOnigError());
		// What it says when there was none.
		return message === '' || message === 'undefined error code' ? scanner : undefined;
	}
}

let scanners = await Scanners.load();
// A scanner of an expression that is not valid cannot be given back.
let lost = 0;

async function create(pattern: string): Promise<any> {
	if (lost > 2000) {
		scanners = await Scanners.load();
		lost = 0;
	}
	const scanner = scanners.create(pattern);
	if (!scanner) { lost++; }
	return scanner;
}

interface Search { text: string; start: number; options: number }

function placesOf(match: any, text: string): ([number, number] | null)[] {
	// A group without a match has the largest number, or the end of the text for
	// both if that is not in ASCII.
	const isAscii = /^[\x00-\x7f]*$/.test(text);
	return match.captureIndices.map((group: { start: number; end: number; length: number }, index: number) =>
		group.start > text.length || !isAscii && index > 0 && group.start === text.length && group.end === text.length ? null : [group.start, group.end]);
}

export async function regexScanner(input: { patterns: string[]; upstream?: string[]; text: string; searches: { start: number; options: number }[] }): Promise<unknown> {
	const patterns = input.upstream ?? input.patterns;
	// With several, the error of one can be gone behind the next.
	const single: any[] = [];
	for (const pattern of patterns) {
		const scanner = await create(pattern);
		if (!scanner) {
			single.forEach(scanner => scanner.dispose());
			return 'not valid';
		}
		single.push(scanner);
	}
	/** When one expression takes too many steps, a scanner finds nothing at all. This is what the others find then. */
	const findSingle = (line: any, start: number, options: number) => {
		let first: any;
		single.forEach((scanner, index) => {
			const match = scanner.findNextMatchSync(line, start, options);
			if (match && (!first || match.captureIndices[0].start < first.captureIndices[0].start)) {
				first = { ...match, index };
			}
		});
		return first;
	};
	try {
		const scanner = scanners.createAll(patterns);
		const line = scanners.line(input.text);
		const result = input.searches.map(({ start, options }) => {
			const match = scanner.findNextMatchSync(line, start, options) ?? findSingle(line, start, options);
			return match ? [match.index, ...placesOf(match, input.text)] : null;
		});
		line.dispose();
		scanner.dispose();
		single.forEach(scanner => scanner.dispose());
		return result;
	} catch (error) {
		scanners = await Scanners.load();
		return `${error}`;
	}
}

/** In `upstream` a repeat has a longer body, when it would be no loop for the wasm. */
export async function regex(input: { pattern: string; upstream?: string; searches: Search[] }): Promise<unknown> {
	const scanner = await create(input.upstream ?? input.pattern);
	if (!scanner) { return 'not valid'; }
	try {
		const result = input.searches.map(({ text, start, options }) => {
			const match = scanner.findNextMatchSync(text, start, options);
			return match && placesOf(match, text);
		});
		scanner.dispose();
		return result;
	} catch (error) {
		scanners = await Scanners.load();
		return `${error}`;
	}
}

export async function regexSyntax(pattern: string): Promise<boolean> {
	const scanner = await create(pattern);
	scanner?.dispose();
	return !!scanner;
}
