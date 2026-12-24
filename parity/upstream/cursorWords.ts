import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { ReplaceCommand, ReplaceCommandThatPreservesSelection, ReplaceCommandThatSelectsText, ReplaceCommandWithOffsetCursorState, ReplaceCommandWithoutChangingPosition, ReplaceOvertypeCommand, ReplaceOvertypeCommandOnCompositionEnd } from '../../upstream/src/vs/editor/common/commands/replaceCommand.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { WordCharacterClassifier } from '../../upstream/src/vs/editor/common/core/wordCharacterClassifier.js';
import { CommandExecutor } from '../../upstream/src/vs/editor/common/cursor/cursor.js';
import { DeleteOperations } from '../../upstream/src/vs/editor/common/cursor/cursorDeleteOperations.js';
import { WordNavigationType, WordOperations, WordPartOperations } from '../../upstream/src/vs/editor/common/cursor/cursorWordOperations.js';
import { CursorConfiguration, SelectionStartKind, SingleCursorState } from '../../upstream/src/vs/editor/common/cursorCommon.js';
import { ICommand, ICursorStateComputerData, IEditOperationBuilder } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { AutoClosingPairs } from '../../upstream/src/vs/editor/common/languages/languageConfiguration.js';
import { CharacterPairSupport } from '../../upstream/src/vs/editor/common/languages/supports/characterPair.js';
import { ITextModel } from '../../upstream/src/vs/editor/common/model.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { computeOptions, createConfigurations, createModel, WrappedView } from './cursorSetup.js';
import { describePosition, describeRange, describeSelection, describeState } from './cursors.js';

/** Splits also inside of words, as `Intl.Segmenter` does for languages that are written without spaces. */
class Segmenter {
	segment(line: string): unknown[] {
		return [...line.matchAll(/[A-Za-z]{1,2}|[^A-Za-z]+/g)].map(match => ({ segment: match[0], index: match.index, isWordLike: /^[A-Za-z]/.test(match[0]) }));
	}
}

const describeOptional = (range: Range | null | undefined) => range ? describeRange(range) : null;
const strategies = ['always', 'languageDefined', 'beforeWhitespace', 'never'] as const;
const editStrategies = ['always', 'auto', 'never'] as const;
const navigationTypes = [WordNavigationType.WordStart, WordNavigationType.WordStartFast, WordNavigationType.WordEnd, WordNavigationType.WordAccessibility];

interface WordsInput {
	text: string;
	width: number;
	indent: number;
	separators: string;
	segments: boolean;
	delete: number;
	brackets: number;
	quotes: number;
	pairs: [string, string][];
	offsets: number[];
	start: number[];
	closed: number[];
}

export function cursorWords(input: WordsInput): unknown {
	const model = createModel(input.text, createConfigurations({}));
	const original = Intl.Segmenter;
	Object.assign(Intl, { Segmenter });
	try {
		const view = input.width === 0 ? null : new WrappedView(model, input.width, input.indent);
		const locales = input.segments ? ['short'] : [];
		const wordSeparators = new WordCharacterClassifier(input.separators, locales);
		const length = model.getValueLength();
		const at = (offset: number) => model.getPositionAt(offset % (length + 1));
		const positions = input.offsets.map(at);
		const [start, end] = input.start.map(at);
		const cursor = new SingleCursorState(Range.fromPositions(start, end), SelectionStartKind.Word, 0, end, 0);
		const context = (selection: Selection, whitespaceHeuristics: boolean) => ({
			wordSeparators, model, selection, whitespaceHeuristics,
			autoClosingDelete: editStrategies[input.delete],
			autoClosingBrackets: strategies[input.brackets],
			autoClosingQuotes: strategies[input.quotes],
			autoClosingPairs: new AutoClosingPairs(new CharacterPairSupport({ autoClosingPairs: input.pairs.map(([open, close]) => ({ open, close })) }).getAutoClosingPairs()),
			autoClosedCharacters: input.closed.map(offset => Range.fromPositions(positions[offset % positions.length])),
		});

		const result: unknown[] = [];
		for (const position of positions) {
			for (const selection of [Selection.fromPositions(position), Selection.fromPositions(start, position)]) {
				result.push([
					...[false, true].flatMap(whitespaceHeuristics => [
						...navigationTypes.flatMap(type => [
							describeOptional(WordOperations.deleteWordLeft(context(selection, whitespaceHeuristics), type)),
							describeOptional(WordOperations.deleteWordRight(context(selection, whitespaceHeuristics), type)),
						]),
						describeOptional(WordPartOperations.deleteWordPartLeft(context(selection, whitespaceHeuristics))),
						describeOptional(WordPartOperations.deleteWordPartRight(context(selection, whitespaceHeuristics))),
					]),
					describeRange(WordOperations.deleteInsideWord(wordSeparators, model, selection)),
					describeRange(WordOperations.deleteInsideWord(wordSeparators, model, selection, true)),
				]);
			}
			const word = WordOperations.getWordAtPosition(model, input.separators, locales, position);
			result.push(word && [word.word, word.startColumn, word.endColumn]);
		}
		// The operations of the cursor also run in the view.
		const config = { wordSeparators: input.separators, wordSegmenterLocales: locales } as unknown as CursorConfiguration;
		const simple = view ?? model;
		for (const modelPosition of positions) {
			const position: Position = view ? view.convertModelPositionToViewPosition(modelPosition) : modelPosition;
			result.push([
				...navigationTypes.flatMap(type => [
					describePosition(WordOperations.moveWordLeft(wordSeparators, simple, position, type, false)),
					describePosition(WordOperations.moveWordLeft(wordSeparators, simple, position, type, true)),
					describePosition(WordOperations.moveWordRight(wordSeparators, simple, position, type)),
				]),
				describePosition(WordPartOperations.moveWordPartLeft(wordSeparators, simple, position, false)),
				describePosition(WordPartOperations.moveWordPartRight(wordSeparators, simple, position)),
				describeState(WordOperations.word(config, simple, cursor, false, position)),
				describeState(WordOperations.word(config, simple, cursor, true, position)),
			]);
		}
		return result;
	} finally {
		Object.assign(Intl, { Segmenter: original });
		model.dispose();
	}
}

interface DeleteInput {
	text: string;
	tabSize: number;
	indentSize: number | null;
	pairs: [string, string][];
	options: Record<string, unknown>;
	operation: number;
	offsets: number[];
	near: number;
	empty: number;
	closed: number;
	commands: CommandInput[];
}

interface CommandInput {
	kind: number;
	insert: string;
	flag: boolean;
	track: boolean | null;
	delta: [number, number];
}

/** Replaces both ends of a range, one of them tracked, and follows a selection. */
class BothEndsCommand implements ICommand {
	private id = '';

	constructor(private readonly range: Range, private readonly text: string, private readonly selection: Selection, private readonly trackPreviousOnEmpty: boolean | null) { }

	getEditOperations(_model: ITextModel, builder: IEditOperationBuilder): void {
		builder.addEditOperation(Range.fromPositions(this.range.getStartPosition()), this.text);
		builder.addTrackedEditOperation(Range.fromPositions(this.range.getEndPosition()), '-');
		this.id = builder.trackSelection(this.selection, this.trackPreviousOnEmpty ?? undefined);
	}

	computeCursorState(_model: ITextModel, helper: ICursorStateComputerData): Selection {
		const edits = helper.getInverseEditOperations();
		return this.trackPreviousOnEmpty ?? true
			? helper.getTrackedSelection(this.id)
			: Selection.fromPositions(edits[0].range.getStartPosition(), edits[edits.length - 1].range.getEndPosition());
	}
}

function createCommand({ kind, insert, flag, track, delta }: CommandInput, range: Selection, other: Selection): ICommand | null {
	switch (kind) {
		case 0: return new ReplaceCommand(range, insert, flag);
		case 1: return new ReplaceOvertypeCommand(range, insert, flag);
		case 2: return new ReplaceCommandThatSelectsText(range, insert);
		case 3: return new ReplaceCommandWithoutChangingPosition(range, insert, flag);
		case 4: return new ReplaceCommandWithOffsetCursorState(range, insert, delta[0], delta[1], flag);
		case 5: return new ReplaceOvertypeCommandOnCompositionEnd(range);
		case 6: return new ReplaceCommandThatPreservesSelection(range, insert, other, flag);
		case 7: return new BothEndsCommand(range, insert, other, track);
		default: return null;
	}
}

function createSelections(model: TextModel, { offsets, near, empty }: DeleteInput): Selection[] {
	const length = model.getValueLength();
	const start = offsets[0] % (length + 1);
	// Behind the opening characters of pairs
	const inPairs = [...model.getValue().matchAll(/\(\)|\{\}|""|''/g)].map(match => match.index + 1);
	const at = (i: number) => model.getPositionAt(
		empty === 2 && inPairs.length > 0 ? inPairs[offsets[i] % inPairs.length]
			: near === 0 ? offsets[i] % (length + 1)
				: Math.min(length, start + offsets[i] % near));
	const result: Selection[] = [];
	for (let i = 0; i < offsets.length; i += 2) {
		result.push(Selection.fromPositions(at(i), empty > 0 || offsets[i + 1] % 3 === 0 ? at(i) : at(i + 1)));
	}
	return result;
}

export function cursorDelete(input: DeleteInput): unknown {
	// A command that fails, as the one that types over a selection with nothing, is ignored.
	const unexpectedErrorHandler = errorHandler.getUnexpectedErrorHandler();
	errorHandler.setUnexpectedErrorHandler(() => { });
	const warn = console.warn;
	console.warn = () => { };
	const configurations = createConfigurations({ autoClosingPairs: input.pairs.map(([open, close]) => ({ open, close })) });
	const model = createModel(input.text, configurations, { tabSize: input.tabSize, indentSize: input.indentSize });
	try {
		const config = new CursorConfiguration('plaintext', model.getOptions(), { options: computeOptions(input.options) } as any, configurations);
		const selections = createSelections(model, input);
		// The numbers of the kinds, without 1, which none has.
		const type = [0, 2, 3, 4, 5, 6][input.operation];
		const describe = (commands: (ICommand | null)[]) => commands.map(command =>
			command instanceof ReplaceCommand ? [describeRange(command['_range']), command['_text']] : null);
		const right = DeleteOperations.deleteRight(type, config, model, selections);
		const left = DeleteOperations.deleteLeft(type, config, model, selections,
			selections.filter((_, i) => (input.closed & (1 << i % 3)) === 0).map(selection => Range.fromPositions(selection.getPosition())));
		// It sorts the list that it gets.
		const cut = DeleteOperations.cut(config, model, selections.slice());

		const executed: unknown[] = [];
		let before = selections;
		for (const round of [input.commands.slice(0, 6), input.commands.slice(6)]) {
			// The controller makes them valid too.
			before = before.map(selection => Selection.fromRange(model.validateRange(selection), selection.getDirection()));
			const commands = before.map((selection, i) => createCommand(round[i], selection, before[before.length - 1]));
			let after: Selection[] | null;
			try {
				after = CommandExecutor.executeCommands(model, before, commands);
			} catch {
				// The edits overlap only when the model has moved them out of the middle of a surrogate pair.
				executed.push('overlapping');
				break;
			}
			executed.push([after && after.map(describeSelection), model.getValue()]);
			if (!after || after.length === 0) {
				break;
			}
			before = after;
		}
		return [
			[right[0], describe(right[1])],
			[left[0], describe(left[1])],
			[cut.type, cut.shouldPushStackElementBefore, cut.shouldPushStackElementAfter, describe(cut.commands)],
			executed,
			// Nothing is tracked any more. It stays there after an error.
			...(executed.at(-1) === 'overlapping' ? [] : [model.getAllDecorations().length]),
		];
	} finally {
		console.warn = warn;
		errorHandler.setUnexpectedErrorHandler(unexpectedErrorHandler);
		model.dispose();
	}
}
