import './browserStandIns.js';
import { SimpleScreenReaderContent } from '../../upstream/src/vs/editor/browser/controller/editContext/native/screenReaderContentSimple.js';
import { SimplePagedScreenReaderStrategy } from '../../upstream/src/vs/editor/browser/controller/editContext/screenReaderUtils.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { describeSelection } from './cursors.js';
import { createConfigurations, createModel, createViewModel } from './cursorSetup.js';

interface Input {
	text: string;
	wordWrapColumn: number | null;
	hidden: [number, number] | null;
	isLimited: boolean;
	linesPerPage: number;
	selection: [number, number | null];
	back: [number, number];
}

export function screenReaderPage(input: Input): unknown {
	const model = createModel(input.text, createConfigurations({}));
	const { viewModel } = createViewModel(model, input.wordWrapColumn ? { wordWrap: 'wordWrapColumn', wordWrapColumn: input.wordWrapColumn } : {}, createConfigurations({}));
	try {
		if (input.hidden && input.hidden[0] + input.hidden[1] <= model.getLineCount()) {
			viewModel.setHiddenAreas([new Range(input.hidden[0], 1, input.hidden[0] + input.hidden[1], 1)]);
		}
		const positionAt = (offset: number) => viewModel.coordinatesConverter.convertModelPositionToViewPosition(model.getPositionAt(offset));
		const [anchor, cursor] = input.selection;
		const state = new SimplePagedScreenReaderStrategy().fromEditorSelection(viewModel, Selection.fromPositions(positionAt(anchor), positionAt(cursor ?? anchor)), input.linesPerPage, input.isLimited);
		const offsets = input.back.map(part => Math.floor(part * state.value.length));
		const [startOffset, endOffset] = [...offsets].sort((a, b) => a - b);
		const direction = offsets[0] <= offsets[1] ? 'forward' : 'backward';
		return [
			state.value,
			state.selectionStart,
			state.selectionEnd,
			...(state.value.includes('…') ? [] : [
				describeSelection((SimpleScreenReaderContent.prototype as any)._getEditorSelectionFromDomRange({ viewModel }, state, direction, { startOffset, endOffset })),
			]),
		];
	} finally {
		viewModel.dispose();
		model.dispose();
	}
}
