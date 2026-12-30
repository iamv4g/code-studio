import type { Grammar, StateStackImpl } from '../../upstream_packages/vscode-textmate/src/grammar/grammar.js';
import { check, keep, measure } from './measure.js';
import { lines, newGrammar, newTheme, registry } from './textmate_example.js';

/** Without the names of the scopes, as the editor asks for them. */
function tokens(grammar: Grammar, lines: string[]): number {
	let state: StateStackImpl | null = null;
	let sum = 0;
	for (const line of lines) {
		const result = grammar.tokenizeLine2(line, state);
		state = result.ruleStack;
		sum += result.tokens.length / 2;
	}
	return sum;
}

const grammar = newGrammar();
let state: StateStackImpl | null = null;
let text = '';
for (const line of lines) {
	const result = grammar.tokenizeLine(line, state);
	state = result.ruleStack;
	for (const token of result.tokens) { text += `${token.startIndex} ${token.scopes.join(' ')} `; }
}
let sum = 0;
for (let i = 0; i < text.length; i++) { sum = (sum * 31 + text.charCodeAt(i)) % 1000003; }
check('scopes', sum);
let numbers = 0;
state = null;
for (const line of lines) {
	const result = grammar.tokenizeLine2(line, state);
	state = result.ruleStack;
	for (const number of result.tokens) { numbers = (numbers * 31 + number) % 1000003; }
}
check('numbers', numbers);

measure('lines: the names of the scopes of one', lines.length, () => {
	let state: StateStackImpl | null = null;
	for (const line of lines) {
		const result = grammar.tokenizeLine(line, state);
		state = result.ruleStack;
		for (const token of result.tokens) { sum += token.scopes.length & 1; }
	}
});
measure('lines: the tokens of one', lines.length, () => {
	sum += tokens(grammar, lines) & 1;
});
// Upstream has only one way. The port stores a grammar for the second one.
for (const way of ['new', 'packed']) {
	measure(`${way}: a grammar with its first line`, 1, () => {
		const grammar = newGrammar();
		sum += tokens(grammar, lines.slice(0, 1)) & 1;
		grammar.dispose();
	});
	measure(`${way}: a grammar with all lines`, 1, () => {
		const grammar = newGrammar();
		sum += tokens(grammar, lines) & 1;
		grammar.dispose();
	});
}
// Upstream has to go over the lines again.
measure('theme: another one for a line', lines.length, () => {
	registry.setTheme(newTheme());
	sum += tokens(grammar, lines) & 1;
});
keep(sum);
