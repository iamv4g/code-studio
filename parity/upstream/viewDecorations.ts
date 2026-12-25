import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { EncodedTokenizationResult, ITokenizationSupport, TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { NullState } from '../../upstream/src/vs/editor/common/languages/nullTokenize.js';
import { IModelDecoration, PositionAffinity } from '../../upstream/src/vs/editor/common/model.js';
import { ModelDecorationOptions, TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { LineDecoration, LineDecorationsNormalizer } from '../../upstream/src/vs/editor/common/viewLayout/lineDecorations.js';
import { IViewDecorationsCollection, InlineDecoration, InlineModelDecorationsComputer } from '../../upstream/src/vs/editor/common/viewModel/inlineDecorations.js';
import { isModelDecorationInComment, isModelDecorationInString, isModelDecorationVisible } from '../../upstream/src/vs/editor/common/viewModel/viewModelDecoration.js';
import { createConfigurations, createModel, WrappedView } from './cursorSetup.js';

interface Decoration {
	id: number;
	from: number;
	to: number;
	inline: string | null;
	before: string | null;
	after: string | null;
	flags: number;
}

interface Input {
	text: string;
	width: number;
	indent: number;
	steps: { reset: boolean; decorations: Decoration[]; from: number; to: number; minimap: boolean }[];
	lineDecorations: [number, number, string, number][];
	cut: [number, number];
}

/**
 * A view where the answer for a single position also depends on the affinity, and on whether a place below hidden lines
 * was asked for. Only decorations of whole lines ask for single positions.
 */
class View extends WrappedView {
	override convertModelPositionToViewPosition(modelPosition: Position, affinity?: PositionAffinity, _allowZeroLineNumber?: boolean, belowHiddenRanges?: boolean): Position {
		const { lineNumber, column } = super.convertModelPositionToViewPosition(modelPosition, affinity);
		return new Position(lineNumber, column + (belowHiddenRanges ? 1 : 0) + (affinity === PositionAffinity.Right ? 1 : 0));
	}

	override convertModelRangeToViewRange(modelRange: Range, affinity?: PositionAffinity): Range {
		return Range.fromPositions(
			super.convertModelPositionToViewPosition(modelRange.getStartPosition(), affinity),
			super.convertModelPositionToViewPosition(modelRange.getEndPosition(), affinity ?? PositionAffinity.Left),
		);
	}
}

/** Knows comments between number signs and strings between quotes. */
export const tokenizer: ITokenizationSupport = {
	getInitialState: () => NullState,
	tokenize: undefined!,
	tokenizeEncoded: (line, _, state) => {
		const tokens = [0, 0];
		let type = 0;
		for (let i = 0; i < line.length; i++) {
			const toggled = line[i] === '#' ? 1 : line[i] === '"' ? 2 : 0;
			if (toggled) {
				type = type === toggled ? 0 : toggled;
				tokens.push(i, type << 8);
			}
		}
		return new EncodedTokenizationResult(new Uint32Array(tokens), [], state);
	},
};

export function viewDecorations(input: Input): unknown {
	const registration = TokenizationRegistry.register('plaintext', tokenizer);
	const model = createModel(input.text, createConfigurations({}));
	try {
		model.tokenization.forceTokenization(model.getLineCount());
		return [runSteps(model, input), runLineDecorations(model.getLineContent(1), input)];
	} finally {
		model.dispose();
		registration.dispose();
	}
}

function runSteps(model: TextModel, input: Input): unknown {
	const view = new View(model, input.width, input.indent);
	let decorations: IModelDecoration[] = [];
	const reads: unknown[] = [];
	const computer = new InlineModelDecorationsComputer({
		getModelDecorations: (viewRange, onlyMinimapDecorations) => {
			reads.push([`${viewRange}`, onlyMinimapDecorations]);
			return decorations;
		},
	}, model, view);
	return input.steps.map(step => {
		if (step.reset) {
			computer.reset();
		}
		decorations = step.decorations.map(decoration => toDecoration(model, decoration));
		reads.length = 0;
		const a = 1 + step.from % view.getLineCount();
		const b = 1 + step.to % view.getLineCount();
		const from = Math.min(a, b);
		const to = Math.max(a, b);
		const result = computer.getDecorations(new Range(from, 1, to, view.getLineMaxColumn(to)), step.minimap);
		return [
			...decorations.map(decoration => [
				isModelDecorationVisible(model, decoration),
				isModelDecorationInComment(model, decoration),
				isModelDecorationInString(model, decoration),
			]),
			describe(result),
			...result.inlineDecorations.map((inline, i) => describeLine(
				view.getLineContent(from + i),
				LineDecoration.filter(inline, from + i, view.getLineMinColumn(from + i), view.getLineMaxColumn(from + i)),
			)),
			computer.getInlineDecorations(1 + step.from % model.getLineCount()).map(line => line.map(describeInline)),
			[...reads],
		];
	});
}

function toDecoration(model: TextModel, { id, from, to, inline, before, after, flags }: Decoration): IModelDecoration {
	const toPosition = (number: number) => {
		const line = 1 + number % model.getLineCount();
		return new Position(line, 1 + Math.floor(number / 1000) % model.getLineMaxColumn(line));
	};
	return {
		id: `${id}`,
		ownerId: 0,
		range: Range.fromPositions(toPosition(from), toPosition(to)),
		options: ModelDecorationOptions.createDynamic({
			description: '',
			inlineClassName: inline,
			beforeContentClassName: before,
			afterContentClassName: after,
			inlineClassNameAffectsLetterSpacing: !!(flags & 1),
			fontFamily: flags & 2 ? 'serif' : null,
			isWholeLine: !!(flags & 4),
			hideInCommentTokens: !!(flags & 8),
			hideInStringTokens: !!(flags & 16),
		}),
	};
}

const describeInline = ({ range, inlineClassName, type }: InlineDecoration) => [`${range}`, inlineClassName, type];

const describe = (result: IViewDecorationsCollection) => [
	result.decorations.map(({ range, options }) => [`${range}`, options.inlineClassName, options.isWholeLine]),
	result.inlineDecorations.map(line => line.map(describeInline)),
	result.hasVariableFonts,
];

const describeLineDecoration = ({ startColumn, endColumn, className, type }: LineDecoration) => [startColumn, endColumn, className, type];

const describeLine = (text: string, decorations: LineDecoration[]) => [
	decorations.map(describeLineDecoration),
	...LineDecorationsNormalizer.normalize(text, decorations.slice().sort(LineDecoration.compare))
		.map(({ startOffset, endOffset, className, metadata }) => [startOffset, endOffset, className, metadata]),
];

/** The decorations of one line that come from a list, so that more of them meet than in the steps. */
function runLineDecorations(text: string, input: Input): unknown {
	const decorations = input.lineDecorations.map(([start, length, className, type]) => new LineDecoration(start, start + length, className, type));
	const [a, b] = input.cut;
	return [
		describeLine(text, decorations),
		describeLine(text, LineDecoration.extractWrapped(decorations, Math.min(a, b), Math.max(a, b))),
		decorations.slice().sort(LineDecoration.compare).map(describeLineDecoration),
		...decorations.slice(1).map((decoration, i) => LineDecoration.equalsArr([decoration], [decorations[i]])),
	];
}
