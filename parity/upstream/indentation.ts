import { Disposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { Event } from '../../upstream/src/vs/base/common/event.js';
import { ColumnSelectionPasteCommand } from '../../upstream/src/vs/editor/common/commands/columnSelectionPasteCommand.js';
import { ShiftCommand } from '../../upstream/src/vs/editor/common/commands/shiftCommand.js';
import { CompositionSurroundSelectionCommand, SurroundSelectionCommand } from '../../upstream/src/vs/editor/common/commands/surroundSelectionCommand.js';
import { TrimTrailingWhitespaceCommand } from '../../upstream/src/vs/editor/common/commands/trimTrailingWhitespaceCommand.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CommandExecutor } from '../../upstream/src/vs/editor/common/cursor/cursor.js';
import { ICommand } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { MetadataConsts } from '../../upstream/src/vs/editor/common/encodedTokenAttributes.js';
import { EncodedTokenizationResult, IState, ITokenizationSupport, TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { getGoodIndentForLine, getIndentActionForType, getIndentForEnter, getIndentMetadata, getInheritIndentForLine, IIndentConverter } from '../../upstream/src/vs/editor/common/languages/autoIndent.js';
import { getEnterAction } from '../../upstream/src/vs/editor/common/languages/enterAction.js';
import { IndentAction, LanguageConfiguration } from '../../upstream/src/vs/editor/common/languages/languageConfiguration.js';
import { ILanguageConfigurationService, ResolvedLanguageConfiguration } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { IndentationContextProcessor, ProcessedIndentRulesSupport } from '../../upstream/src/vs/editor/common/languages/supports/indentationLineProcessor.js';
import { createModel } from './cursorSetup.js';

/** The rules of the languages. `parity/lib/scenarios/indentation.dart` has the same. */
export const indentationLanguages: LanguageConfiguration[] = [
	// As TypeScript
	{
		brackets: [['${', '}'], ['{', '}'], ['[', ']'], ['(', ')']],
		autoClosingPairs: [{ open: '{', close: '}' }, { open: '(', close: ')' }],
		indentationRules: {
			decreaseIndentPattern: /^((?!.*?\/\*).*\*\/)?\s*[\}\]\)].*$/,
			increaseIndentPattern: /^((?!\/\/).)*(\{([^}"'`]*|(\t|[ ])*\/\/.*)|\([^)"'`]*|\[[^\]"'`]*)$/,
			unIndentedLinePattern: /^(\t|[ ])*[ ]\*[^/]*\*\/\s*$|^(\t|[ ])*[ ]\*\/\s*$|^(\t|[ ])*[ ]\*([ ]([^\*]|\*(?!\/))*)?$/,
			indentNextLinePattern: /^((.*=>\s*)|((.*[^\w]+|\s*)(if|while|for)\s*\(.*\)\s*))$/,
		},
		onEnterRules: [
			{ beforeText: /^\s*\/\*\*(?!\/)([^\*]|\*(?!\/))*$/, afterText: /^\s*\*\/$/, action: { indentAction: IndentAction.IndentOutdent, appendText: ' * ' } },
			{ beforeText: /^\s*\/\*\*(?!\/)([^\*]|\*(?!\/))*$/, action: { indentAction: IndentAction.None, appendText: ' * ' } },
			{ beforeText: /^(\t|[ ])*[ ]\*([ ]([^\*]|\*(?!\/))*)?$/, previousLineText: /(?=^(\s*(\/\*\*|\*)).*)(?=(?!(\s*\*\/)))/, action: { indentAction: IndentAction.None, appendText: '* ' } },
			{ beforeText: /^(\t|[ ])*[ ]\*\/\s*$/, action: { indentAction: IndentAction.None, removeText: 1 } },
		],
	},
	// With words for brackets, and each kind of rule for Enter
	{
		brackets: [['begin', 'end'], ['(', ')']],
		autoClosingPairs: [{ open: '(', close: ')' }],
		indentationRules: {
			decreaseIndentPattern: /^\s*(end|else)\b/,
			increaseIndentPattern: /\b(begin|else)\s*$/,
			unIndentedLinePattern: /^\s*#/,
			indentNextLinePattern: /=>\s*$/,
		},
		onEnterRules: [
			{ beforeText: /^\s*return\b.*$/, action: { indentAction: IndentAction.Outdent } },
			{ beforeText: /\bx$/, previousLineText: /^\s*#/, action: { indentAction: IndentAction.None, removeText: 9 } },
			{ beforeText: /\bif\b.*$/, afterText: /^\s*end/, action: { indentAction: IndentAction.IndentOutdent } },
			{ beforeText: /=>\s*$/, action: { indentAction: IndentAction.Indent, appendText: '  ', removeText: 1 } },
		],
	},
	// Without rules for the indentation, and with none at all
	{ brackets: [['(', ')']] },
	{},
];

class State implements IState {
	/** `kind` is that of the token that goes on in the next line. */
	constructor(readonly inner: boolean, readonly kind: number) { }
	clone() { return this; }
	equals(other: IState) { return other instanceof State && other.inner === this.inner && other.kind === this.kind; }
}

/** `<` and `>` enclose the other language. The kinds of the tokens are 1 for a comment, 2 a string, 3 a regular expression. All count for the tree of the brackets, as with a grammar. */
const createTokenizer = (isLikeGrammar: boolean): ITokenizationSupport => ({
	getInitialState: () => new State(false, 0),
	tokenize: undefined!,
	tokenizeEncoded: (line, _hasEOL, state) => {
		let { inner, kind } = state as State;
		const tokens: number[] = [];
		for (let i = 0; i <= line.length; i++) {
			const next = line.substring(i, i + 2);
			const begins = isLikeGrammar && kind === 0 && (next === '/*' || next === '//');
			if (begins) {
				kind = next === '/*' ? 1 : 5;
			}
			const metadata = (inner ? 2 : 1) | (kind === 4 ? 2 : kind === 5 ? 1 : kind) << 8 | MetadataConsts.BALANCED_BRACKETS_MASK;
			if (tokens.length === 0 || i < line.length && tokens.at(-1) !== metadata) {
				tokens.push(i, metadata);
			}
			if (begins) {
				continue;
			}
			if (kind === 0) {
				kind = next === '/*' ? 1 : line[i] === '"' ? 2 : line[i] === '`' ? (isLikeGrammar ? 4 : 3) : 0;
				inner = line[i] === '<' || inner && line[i] !== '>';
			} else if (kind === 5) {
				continue;
			} else if (kind === 1 ? line.substring(i - 1, i + 1) === '*/' : line[i] === (kind === 2 ? '"' : '`')) {
				kind = 0;
			}
		}
		return new EncodedTokenizationResult(new Uint32Array(tokens), [], new State(inner, kind === 1 || kind === 4 ? kind : 0));
	},
});

export const twoLanguagesTokenizer = createTokenizer(false);

/** The same, but "`" is for a string that can have several lines, `//` begins a comment, and what begins one belongs to it. */
export const longStringsTokenizer = createTokenizer(true);

export const twoLanguageNames = ['outer', 'inner'];

/** Gives each of the two languages its configuration. The first is that of the text. */
export function createTwoLanguages(configurations: LanguageConfiguration[]): ILanguageConfigurationService {
	const resolved = twoLanguageNames.map((name, i) => new ResolvedLanguageConfiguration(name, configurations[i]));
	const unknown = new ResolvedLanguageConfiguration('unknown', {});
	return { onDidChange: Event.None, getLanguageConfiguration: (id: string) => resolved[twoLanguageNames.indexOf(id)] ?? unknown } as unknown as ILanguageConfigurationService;
}

interface Input {
	lines: string[];
	languages: [number, number];
	tabSize: number;
	indentSize: number;
	insertSpaces: boolean;
	autoIndent: number;
	useTabStops: boolean;
	character: string;
	indentation: string;
	tokenized: number;
	/** Which of the functions is called first. */
	first: number;
	/** Whether they are called at all. */
	describes: boolean;
	kind: number;
	flag: boolean;
	texts: string[];
	offsets: number[];
}

export function indentation(input: Input): unknown {
	const service = createTwoLanguages(input.languages.map(index => indentationLanguages[index]));
	const outer = service.getLanguageConfiguration('outer');
	const registration = TokenizationRegistry.register('outer', twoLanguagesTokenizer) ?? Disposable.None;
	const { tabSize, indentSize, insertSpaces, autoIndent } = input;
	const model = createModel(input.lines.join('\n'), service, { tabSize, indentSize, insertSpaces, languages: twoLanguageNames });
	try {
		const converter: IIndentConverter = {
			shiftIndent: s => ShiftCommand.shiftIndent(s, s.length + 1, tabSize, indentSize, insertSpaces),
			unshiftIndent: s => ShiftCommand.unshiftIndent(s, s.length + 1, tabSize, indentSize, insertSpaces),
		};
		model.tokenization.forceTokenization(1 + input.tokenized % model.getLineCount());
		const length = model.getValueLength();
		// As the controller, which puts no cursor in the middle of a surrogate pair.
		const at = (i: number) => model.validatePosition(model.getPositionAt(input.offsets[i] % (length + 1)));
		const selections: Selection[] = [];
		for (let i = 0; i < input.offsets.length; i += 2) {
			selections.push(Selection.fromPositions(at(i), input.offsets[i + 1] % 3 === 0 ? at(i) : at(i + 1)));
		}
		const [first] = selections;

		// Trims before the others make the tokens of all lines
		const trim = new TrimTrailingWhitespaceCommand(first, selections.map(selection => selection.getPosition()), input.flag);
		const trimmed: unknown[] = [];
		trim.getEditOperations(model, {
			addEditOperation: (range: Range, text: string | null) => trimmed.push([String(range), text]),
			addTrackedEditOperation: undefined!,
			trackSelection: () => '',
		} as any);

		const rules = !input.describes ? null : selections.map(selection => {
			const line = selection.startLineNumber;
			const range = Range.lift(selection);
			const parts: (() => unknown)[] = [
				() => [true, false].map(honor => {
					const result = getInheritIndentForLine(autoIndent, model, line, honor, service);
					return result && [result.indentation, result.action !== null, result.line ?? null];
				}),
				() => getGoodIndentForLine(autoIndent, model, model.getLanguageIdAtPosition(line, 1), line, converter, service),
				() => {
					const enter = getIndentForEnter(autoIndent, model, range, converter, service);
					return enter && [enter.beforeEnter, enter.afterEnter];
				},
				() => getIndentActionForType({ autoIndent, autoClosingPairs: outer.getAutoClosingPairs() } as any, model, range, input.character, converter, service),
				() => {
					const action = getEnterAction(autoIndent, model, range, service);
					return action && [action.indentAction, action.appendText, action.removeText, action.indentation];
				},
				() => getIndentMetadata(model, line, service),
				() => {
					const context = new IndentationContextProcessor(model, service).getProcessedTokenContextAroundRange(range);
					return [context.beforeRangeProcessedTokens, context.afterRangeProcessedTokens, context.previousLineProcessedTokens].map(tokens => tokens.getLineContent());
				},
				() => {
					const support = outer.indentRulesSupport;
					const processed = support && new ProcessedIndentRulesSupport(model, support, service);
					return processed ? [undefined, input.indentation].map(indentation => [
						processed.shouldIncrease(line, indentation), processed.shouldDecrease(line, indentation),
						processed.shouldIgnore(line, indentation), processed.shouldIndentNextLine(line, indentation),
					]) : null;
				},
			];
			// Each of them is sometimes the first one and makes the tokens.
			return parts.map((_, i) => parts[(input.first + i) % parts.length]());
		});

		const commands = selections.map((selection): ICommand => {
			switch (input.kind) {
				case 0: return new TrimTrailingWhitespaceCommand(selection, selections.map(selection => selection.getPosition()), input.flag);
				case 1: return new SurroundSelectionCommand(selection, input.texts[0] || '(', input.texts[1] ?? '');
				case 2: return new CompositionSurroundSelectionCommand(selection.getPosition(), input.texts[0] || '(', input.texts[1] ?? '');
				// Upstream throws for an empty block in this mode, see port/notes/cursor.md.
				case 3: return new ColumnSelectionPasteCommand(selection, input.texts, tabSize, input.flag && input.texts.some(text => text !== ''));
				default: return new ShiftCommand(selection, { isUnshift: input.flag, tabSize, indentSize, insertSpaces, useTabStops: input.useTabStops, autoIndent }, service);
			}
		});
		const after = CommandExecutor.executeCommands(model, selections, commands);
		return [trimmed, rules, after && after.map(selection => `${selection} ${selection.getDirection()}`), model.getValue()];
	} finally {
		model.dispose();
		registration.dispose();
	}
}
