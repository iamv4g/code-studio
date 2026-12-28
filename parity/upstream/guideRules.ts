import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { IViewModel } from '../../upstream/src/vs/editor/common/viewModel.js';
import { getLinesBracketGuides } from './textModelBrackets.js';

/** The guide of a pair that ends below the last line that is asked for; `getLinesBracketGuides` explains it. */
export function useRuleOfLastLine(model: TextModel): void {
	const { guides } = model;
	const original = guides.getLinesBracketGuides.bind(guides);
	const plain = { guides: { getLinesBracketGuides: original }, getLineCount: () => model.getLineCount() } as unknown as TextModel;
	guides.getLinesBracketGuides = (start, end, position, options) => getLinesBracketGuides(plain, start, end, position as Position | null, options);
}

/** The guides of the parts of a wrapped line; port/notes/view_model.md explains it. */
export function useRuleOfWrappedLines(viewModel: IViewModel): void {
	const { getLinesIndentGuides } = viewModel;
	viewModel.getLinesIndentGuides = (from, to) => Array.from({ length: to - from + 1 }, (_, i) => {
		let first = from + i;
		while (first > 1 && viewModel.getViewLineContinuesWithWrappedLine(first - 1)) {
			first--;
		}
		return from + i > first && viewModel.getLineMinColumn(from + i) === 1 ? 0 : getLinesIndentGuides.call(viewModel, first, first)[0];
	});
}
