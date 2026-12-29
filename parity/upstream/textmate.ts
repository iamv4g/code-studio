import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import { Registry, type StateStack } from '../../upstream_packages/vscode-textmate/src/main.js';

const require = createRequire(import.meta.url);
const { loadWASM, createOnigScanner, createOnigString } = require('vscode-oniguruma');
const wasm = readFileSync(require.resolve('vscode-oniguruma/release/onig.wasm'));
export const loaded = loadWASM(wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.length));

export const onigLib = { createOnigScanner, createOnigString };

interface Input { grammars: { scopeName: string }[]; injected: string[]; lines: string[] }

/** What the method `equals` leaves out, though the next line depends on it. */
function haveSameRest(a: any, b: any): boolean {
	return a === b || a.beginRuleCapturedEOL === b.beginRuleCapturedEOL && namesOf(a) === namesOf(b) && (!a.parent || haveSameRest(a.parent, b.parent));
}

function namesOf(state: any): string {
	return state.nameScopesList?.getScopeNames().join(' ');
}

export async function textmateLines({ grammars, injected, lines }: Input): Promise<unknown> {
	await loaded;
	const registry = new Registry({
		onigLib: Promise.resolve(onigLib),
		loadGrammar: async () => undefined,
	});
	try {
		// The registry would not load a grammar that only captures include.
		for (const grammar of grammars.slice(1)) { await registry.addGrammar(grammar as any); }
		const grammar = await registry.addGrammar(grammars[0] as any, injected);
		let state: StateStack | null = null;
		return lines.map(line => {
			const result = grammar.tokenizeLine(line, state);
			const isSame = state !== null && result.ruleStack.equals(state) && haveSameRest(result.ruleStack, state);
			state = result.ruleStack;
			return [result.tokens.map(({ startIndex, scopes }) => [startIndex, ...scopes]), isSame];
		});
	} catch (error) {
		// A rule that has itself in a part of its match.
		if (error instanceof RangeError) { return 'gave up'; }
		return `${error}`;
	} finally {
		registry.dispose();
	}
}
