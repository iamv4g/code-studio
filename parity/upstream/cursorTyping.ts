import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { Disposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CommandExecutor } from '../../upstream/src/vs/editor/common/cursor/cursor.js';
import { BaseTypeWithAutoClosingCommand, EnterOperation } from '../../upstream/src/vs/editor/common/cursor/cursorTypeEditOperations.js';
import { CompositionOutcome, TypeOperations } from '../../upstream/src/vs/editor/common/cursor/cursorTypeOperations.js';
import { CursorConfiguration, EditOperationResult, EditOperationType } from '../../upstream/src/vs/editor/common/cursorCommon.js';
import { ICommand } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { InputMode } from '../../upstream/src/vs/editor/common/inputMode.js';
import { TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { LanguageConfiguration } from '../../upstream/src/vs/editor/common/languages/languageConfiguration.js';
import { ILanguageConfigurationService } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { TrackedRangeStickiness } from '../../upstream/src/vs/editor/common/model.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import './composition.js';
import { describeSelection } from './cursors.js';
import { computeOptions, createModel } from './cursorSetup.js';
import { createTwoLanguages, indentationLanguages, twoLanguageNames, twoLanguagesTokenizer } from './indentation.js';

/** The languages. `parity/lib/scenarios/cursor_typing.dart` has the same. */
export const typingLanguages: LanguageConfiguration[] = [
	{
		...indentationLanguages[0],
		comments: { lineComment: '//', blockComment: ['/*', '*/'] },
		autoClosingPairs: [
			{ open: '{', close: '}' },
			{ open: '[', close: ']' },
			{ open: '(', close: ')' },
			{ open: '\'', close: '\'', notIn: ['string', 'comment'] },
			{ open: '"', close: '"', notIn: ['string'] },
			{ open: '`', close: '`', notIn: ['string', 'comment'] },
			{ open: '/**', close: ' */', notIn: ['string'] },
		],
		surroundingPairs: [
			{ open: '{', close: '}' },
			{ open: '(', close: ')' },
			{ open: '"', close: '"' },
			{ open: '\'', close: '\'' },
			{ open: '<', close: '>' },
		],
	},
	// Pairs with several characters, which contain each other
	{
		...indentationLanguages[1],
		autoClosingPairs: [
			{ open: '(', close: ')' },
			{ open: '(*', close: '*)', notIn: ['string'] },
			{ open: 'begin', close: 'end', notIn: ['comment'] },
			// This one also moves its line to the left.
			{ open: 'else', close: ' fi' },
			{ open: '"', close: '"', notIn: ['string'] },
			{ open: 'f"', close: '"', notIn: ['string'] },
			{ open: '{', close: '}', beforeText: /^\s*x*\{$/ },
		],
		surroundingPairs: [
			{ open: '(', close: ')' },
			{ open: '*', close: '**' },
			{ open: '"', close: '"' },
		],
		autoCloseBefore: ' x)',
	},
	indentationLanguages[2],
	indentationLanguages[3],
];

interface Input {
	lines: string[];
	languages: [number, number];
	tabSize: number;
	indentSize: number;
	insertSpaces: boolean;
	overtypes: boolean;
	options: Record<string, unknown>;
	tokenized: number;
	/** Whether the editor has the time to make all tokens between two keys. */
	rests: boolean;
	offsets: number[];
	steps: [string, ...any[]][];
}

/** The numbers of the kinds, without 1, which none has. */
const types = [0, 2, 3, 4, 5, 6];

class Run {
	private readonly service: ILanguageConfigurationService;
	readonly model: TextModel;
	private readonly config: CursorConfiguration;
	private selections: Selection[] = [];
	private type = EditOperationType.Other;
	/** The tracked ranges of the closing characters that the editor has typed. */
	private readonly closed: string[] = [];
	private readonly results: unknown[] = [];

	constructor(private readonly input: Input) {
		this.service = createTwoLanguages(input.languages.map(index => typingLanguages[index]));
		const { tabSize, indentSize, insertSpaces } = input;
		this.model = createModel(input.lines.join('\n'), this.service, { tabSize, indentSize, insertSpaces, languages: twoLanguageNames });
		this.config = new CursorConfiguration(twoLanguageNames[0], this.model.getOptions(), { options: computeOptions(input.options) } as any, this.service);
	}

	run(): unknown {
		const { model, input } = this;
		model.tokenization.forceTokenization(1 + input.tokenized % model.getLineCount());
		this.move(input.offsets);
		for (const step of input.steps) {
			try {
				this.step(step);
			} catch {
				// The edits overlap only when the model has moved them out of the middle of a surrogate pair.
				return [this.results, 'overlapping'];
			}
			if (this.selections.length === 0) {
				break;
			}
		}

		const undone: string[] = [];
		while (model.canUndo() && undone.length < 40) {
			model.undo();
			undone.push(model.getValue());
		}
		let redone = 0;
		while (model.canRedo() && redone < 40) {
			model.redo();
			redone++;
		}
		return [this.results, undone, redone, model.getValue()];
	}

	private move(offsets: number[]): void {
		const length = this.model.getValueLength();
		const at = (i: number) => this.model.validatePosition(this.model.getPositionAt(offsets[i] % (length + 1)));
		this.selections = [];
		for (let i = 0; i < offsets.length; i += 2) {
			this.selections.push(Selection.fromPositions(at(i), offsets[i + 1] % 3 > 0 ? at(i) : at(i + 1)));
		}
		this.type = EditOperationType.Other;
	}

	private get autoClosedCharacters(): Range[] {
		return this.closed.map(id => this.model._getTrackedRange(id)).filter((range): range is Range => range !== null && !range.isEmpty());
	}

	/** Makes the tokens, as the editor does in the background. */
	private rest(): void {
		if (this.input.rests) {
			this.model.tokenization.forceTokenization(this.model.getLineCount());
		}
	}

	private step([kind, ...args]: [string, ...any[]]): void {
		const { config, model } = this;
		this.rest();
		switch (kind) {
			case 'type':
				for (const character of args) {
					this.rest();
					this.execute(TypeOperations.typeWithInterceptors(false, this.type, config, model, this.selections, this.autoClosedCharacters, character));
				}
				break;
			case 'only': this.execute(TypeOperations.typeWithoutInterceptors(this.type, config, model, this.selections, args[0])); break;
			case 'tab': this.runCommands(TypeOperations.tab(config, model, this.selections)); break;
			case 'indent': this.runCommands(TypeOperations.indent(config, model, this.selections)); break;
			case 'outdent': this.runCommands(TypeOperations.outdent(config, model, this.selections)); break;
			case 'before': this.runCommands(EnterOperation.lineInsertBefore(config, model, this.selections)); break;
			case 'after': this.runCommands(EnterOperation.lineInsertAfter(config, model, this.selections)); break;
			case 'break': this.runCommands(EnterOperation.lineBreakInsert(config, model, this.selections)); break;
			// It sorts the list that it gets.
			case 'paste': this.execute(TypeOperations.paste(config, model, this.selections.slice(), args[0], args[1], args[2] ?? [], args[3])); break;
			case 'replace': this.replace(args[0], args[1], args[2], args[3]); break;
			case 'compose': this.compose(args[0], args[1], args[2]); break;
			case 'move': this.move(args[0]); break;
			default: throw new Error(kind);
		}
	}

	private replace(text: string, before: number, after: number, delta: number): void {
		this.execute(TypeOperations.compositionType(this.type, this.config, this.model, this.selections, text, before, after, delta));
	}

	private compose(texts: string[], inside: number, outcome: number): void {
		const deleted = this.selections.map(selection => this.model.getValueInRange(selection));
		this.execute(TypeOperations.typeWithInterceptors(true, this.type, this.config, this.model, this.selections, this.autoClosedCharacters, texts[0]));
		let delta = 0;
		for (let i = 1; i < texts.length; i++) {
			// The cursor is before the last character sometimes, but not at the end.
			const next = i < texts.length - 1 && i % 4 === inside ? -1 : 0;
			this.replace(texts[i], texts[i - 1].length + delta, 0 - delta, next);
			delta = next;
		}
		const text = texts[texts.length - 1];
		const compositions = outcome === 0 ? null : this.selections.map((selection, i) => new CompositionOutcome(
			outcome === 1 ? '' : deleted[i],
			outcome === 2 ? 1 : 0,
			deleted[i].length - (outcome === 3 ? 1 : 0),
			outcome === 4 && i > 0 ? `${text} ` : text,
			text.length,
			text.length,
			Range.fromPositions(selection.getPosition().delta(0, -text.length), selection.getPosition()),
		));
		this.execute(TypeOperations.compositionEndWithInterceptors(this.type, this.config, this.model, compositions, this.selections, this.autoClosedCharacters));
	}

	/** Runs commands that are no operation of their own, as the controller. */
	private runCommands(commands: ICommand[]): void {
		this.execute(new EditOperationResult(EditOperationType.Other, commands, { shouldPushStackElementBefore: true, shouldPushStackElementAfter: true }));
	}

	private execute(result: EditOperationResult | null): void {
		if (!result) {
			this.results.push(null);
			return;
		}
		if (this.selections.length === 0) {
			return;
		}
		const { model } = this;
		if (result.shouldPushStackElementBefore) {
			model.pushStackElement();
		}
		const after = CommandExecutor.executeCommands(model, this.selections, result.commands);
		if (result.shouldPushStackElementAfter) {
			model.pushStackElement();
		}
		this.type = result.type;
		// The controller makes them valid too.
		this.selections = (after ?? this.selections).map(selection => Selection.fromRange(model.validateRange(selection), selection.getDirection()));
		const pairs = result.commands.filter((command): command is BaseTypeWithAutoClosingCommand =>
			command instanceof BaseTypeWithAutoClosingCommand && command.closeCharacterRange !== null);
		for (const { closeCharacterRange } of pairs) {
			this.closed.push(model._setTrackedRange(null, closeCharacterRange!, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges));
		}
		this.results.push([
			types.indexOf(result.type),
			result.shouldPushStackElementBefore,
			result.shouldPushStackElementAfter,
			result.followUp !== undefined,
			after && after.map(describeSelection),
			model.getValue(),
			pairs.map(({ closeCharacterRange, enclosingRange }) => [String(closeCharacterRange), String(enclosingRange)]),
		]);
		if (after && result.followUp) {
			this.execute(result.followUp(this.selections));
		}
	}
}

export function cursorTyping(input: Input): unknown {
	const registration = TokenizationRegistry.register(twoLanguageNames[0], twoLanguagesTokenizer) ?? Disposable.None;
	// A command that fails, as the one that types over a selection with nothing, is ignored.
	const unexpectedErrorHandler = errorHandler.getUnexpectedErrorHandler();
	errorHandler.setUnexpectedErrorHandler(() => { });
	InputMode.setInputMode(input.overtypes ? 'overtype' : 'insert');
	const run = new Run(input);
	try {
		return run.run();
	} finally {
		run.model.dispose();
		InputMode.setInputMode('insert');
		errorHandler.setUnexpectedErrorHandler(unexpectedErrorHandler);
		registration.dispose();
	}
}
