import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { PositionAffinity } from '../../upstream/src/vs/editor/common/model.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { ModelLineProjectionData } from '../../upstream/src/vs/editor/common/modelLineProjectionData.js';
import { ViewLineData } from '../../upstream/src/vs/editor/common/viewModel.js';
import { createModelLineProjection } from '../../upstream/src/vs/editor/common/viewModel/modelLineProjection.js';
import { createConfigurations, createModel } from './cursorSetup.js';
import { tokenizer } from './viewDecorations.js';

interface Input {
	text: string;
	injections: { offset: number; content: string; className: string | null }[];
	breakOffsets: number[] | null;
	indent: number;
	tokenized: boolean;
	from: number;
	count: number;
	baseViewLineNumber: number;
}

const affinities = [PositionAffinity.Left, PositionAffinity.Right, PositionAffinity.None, PositionAffinity.LeftOfInjectedText, PositionAffinity.RightOfInjectedText];

export function lineProjection(input: Input): unknown {
	const registration = TokenizationRegistry.register('plaintext', tokenizer);
	const model = createModel(`before\n${input.text}\nafter`, createConfigurations({}));
	try {
		if (input.tokenized) {
			model.tokenization.forceTokenization(2);
		}
		return run(model, input);
	} finally {
		model.dispose();
		registration.dispose();
	}
}

function run(model: TextModel, { injections, breakOffsets, indent, from, count, baseViewLineNumber: base }: Input): unknown {
	const line = createModelLineProjection(breakOffsets && new ModelLineProjectionData(
		injections.length ? injections.map(({ offset }) => offset) : null,
		injections.length ? injections.map(({ content, className }) => ({ content, inlineClassName: className })) : null,
		breakOffsets,
		breakOffsets.map(offset => offset + 0.5),
		indent,
	), true);
	const visible = [line.isVisible(), line.getViewLineCount()];
	const hidden = line.setVisible(false);
	const invisible = [hidden.isVisible(), hidden.getViewLineCount()];
	const shown = hidden.setVisible(true);
	const lineCount = shown.getViewLineCount();
	const lines = Array.from({ length: lineCount }, (_, i) => {
		const minColumn = shown.getViewLineMinColumn(model, 2, i);
		const maxColumn = shown.getViewLineMaxColumn(model, 2, i);
		return [
			shown.getViewLineContent(model, 2, i),
			shown.getViewLineLength(model, 2, i),
			minColumn,
			maxColumn,
			shown.getViewLineContinuesWithWrappedLine(i),
			...Array.from({ length: maxColumn - minColumn + 1 }, (_, j) => [
				shown.getModelColumnOfViewPosition(i, minColumn + j),
				shown.getInjectedTextAt(i, minColumn + j)?.options.content ?? null,
				...affinities.map(affinity => `${shown.normalizePosition(i, new Position(base + i, minColumn + j), affinity)}`),
			]),
		];
	});
	const start = from % lineCount;
	const length = 1 + count % (lineCount - start);
	const data: (ViewLineData | null)[] = [];
	shown.getViewLinesData(model, 2, start, length, base, 0, new Array(length).fill(true), data);
	return [
		visible,
		invisible,
		[shown.isVisible(), lineCount, shown.getProjectionData() !== null],
		...lines,
		...Array.from({ length: model.getLineMaxColumn(2) }, (_, i) => [
			shown.getViewLineNumberOfModelPosition(base, i + 1),
			`${shown.getViewPositionOfModelPosition(base, i + 1)}`,
			...affinities.map(affinity => `${shown.getViewPositionOfModelPosition(base, i + 1, affinity)}`),
		]),
		data.map(line => describeViewLine(line!)),
	];
}

export function describeViewLine(line: ViewLineData): unknown {
	return [
		line.content,
		line.continuesWithWrappedLine,
		line.minColumn,
		line.maxColumn,
		line.startVisibleColumn,
		line.tokens.getLineContent(),
		...Array.from({ length: line.tokens.getCount() }, (_, i) => [line.tokens.getEndOffset(i), line.tokens.getMetadata(i)]),
		...(line.inlineDecorations ?? []).map(({ range, inlineClassName, type }) => [`${range}`, inlineClassName, type]),
	];
}
