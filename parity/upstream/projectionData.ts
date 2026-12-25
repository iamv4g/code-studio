import { InjectedTextCursorStops, InjectedTextOptions, PositionAffinity } from '../../upstream/src/vs/editor/common/model.js';
import { ModelLineProjectionData } from '../../upstream/src/vs/editor/common/modelLineProjectionData.js';
import { InjectedTextInlineDecorationsComputer } from '../../upstream/src/vs/editor/common/viewModel/inlineDecorations.js';

interface Input {
	injections: { offset: number; length: number; className: string | null; affectsLetterSpacing: boolean; widthInEm: number | null; cursorStops: number | null }[];
	breakOffsets: number[];
	indent: number;
	baseViewLineNumber: number;
}

const affinities = [PositionAffinity.Left, PositionAffinity.Right, PositionAffinity.None, PositionAffinity.LeftOfInjectedText, PositionAffinity.RightOfInjectedText];

export function projectionData(input: Input): unknown {
	const { breakOffsets, indent, baseViewLineNumber: base } = input;
	const hasInjections = input.injections.length > 0;
	const offsets = hasInjections ? input.injections.map(({ offset }) => offset) : null;
	const options = hasInjections ? input.injections.map(({ length, className, affectsLetterSpacing, widthInEm, cursorStops }): InjectedTextOptions => ({
		content: 'x'.repeat(length),
		inlineClassName: className,
		inlineClassNameAffectsLetterSpacing: affectsLetterSpacing,
		widthInEm: widthInEm ?? undefined,
		cursorStops: cursorStops === null ? undefined : cursorStops as InjectedTextCursorStops,
	})) : null;
	const data = new ModelLineProjectionData(offsets, options, breakOffsets, [], indent);
	const computer = new InjectedTextInlineDecorationsComputer({
		getInjectionOptions: () => options,
		getInjectionOffsets: () => offsets,
		getBreakOffsets: () => breakOffsets,
		getWrappedTextIndentLength: () => indent,
		getBaseViewLineNumber: () => base,
	});
	const lines = [];
	for (let line = 0; line < data.getOutputLineCount(); line++) {
		const places = [];
		for (let offset = 0; offset <= data.getMaxOutputOffset(line) + 1; offset++) {
			const injected = data.getInjectedText(line, offset);
			places.push([
				data.translateToInputOffset(line, offset),
				...affinities.map(affinity => `${data.normalizeOutputPosition(line, offset, affinity)}`),
				injected && [injected.options.content, injected.options.inlineClassName],
			]);
		}
		lines.push([data.getMinOutputOffset(line), data.getMaxOutputOffset(line), data.getLineLength(line), ...places]);
	}
	return [
		data.getOutputLineCount(),
		...lines,
		...Array.from({ length: 15 }, (_, offset) => [
			`${data.translateToOutputPosition(offset)}`,
			...affinities.map(affinity => `${data.translateToOutputPosition(offset, affinity).toPosition(base)}`),
		]),
		computer.getInlineDecorations(1).map(line => line.map(({ range, inlineClassName, type }) => [`${range}`, inlineClassName, type])),
	];
}
