import { BalancedBracketSelectors, LineFonts } from '../../upstream_packages/vscode-textmate/src/grammar/grammar.js';
import { Registry, type IRawTheme, type StateStack } from '../../upstream_packages/vscode-textmate/src/main.js';
import { loaded, onigLib } from './textmate.js';

interface Input {
	grammars: { scopeName: string }[];
	injected: string[];
	lines: string[];
	theme: IRawTheme;
	languageId: number;
	embeddedLanguages: { [scope: string]: number };
	tokenTypes: { [selector: string]: number };
	balanced: string[];
	unbalanced: string[];
}

// The tokens leave out what ends before the last one did. The fonts do not.
const produceFromScopes = LineFonts.prototype.produceFromScopes;
LineFonts.prototype.produceFromScopes = function (scopes, endIndex) {
	if (endIndex > (this as any)._lastIndex) { produceFromScopes.call(this, scopes, endIndex); }
};

export async function textmateColors(input: Input): Promise<unknown> {
	await loaded;
	const registry = new Registry({ onigLib: Promise.resolve(onigLib), loadGrammar: async () => undefined, theme: input.theme });
	try {
		const [first, ...others] = input.grammars;
		for (const grammar of others) { await registry.addGrammar(grammar as any); }
		// The method `addGrammar` takes neither types nor selectors.
		(registry as any)._syncRegistry.addGrammar(first, input.injected);
		const grammar = await (registry as any)._grammarForScopeName(first.scopeName, input.languageId, input.embeddedLanguages, input.tokenTypes, new BalancedBracketSelectors(input.balanced, input.unbalanced));
		let state: StateStack | null = null;
		return input.lines.map(line => {
			const result = grammar.tokenizeLine2(line, state);
			state = result.ruleStack;
			return [
				[...result.tokens],
				result.fonts
					// The last one can have the end of the line, which is no part of it.
					.map((font: any) => [font.startIndex, Math.min(font.endIndex, line.length), font.fontFamily || null, font.fontSizeMultiplier || null, font.lineHeightMultiplier || null])
					.filter(([start, end]: number[]) => start < end),
			];
		});
	} catch (error) {
		// A rule that has itself in a part of its match.
		if (error instanceof RangeError) { return 'gave up'; }
		return `${error}`;
	} finally {
		registry.dispose();
	}
}
