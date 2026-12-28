import './browserStandIns.js';
import { CopyOptions, generateDataToCopyAndStoreInMemory } from '../../upstream/src/vs/editor/browser/controller/editContext/clipboardUtils.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { createConfigurations, createModel, createViewModel } from './cursorSetup.js';

interface Input {
	text: string;
	more: number;
	language: string;
	selections: [number, number][];
	isBlock: boolean;
	options: { emptySelectionClipboard: boolean; copyWithSyntaxHighlighting: boolean };
	alwaysInColors: boolean;
}

export function textToCopy(input: Input): unknown {
	const model = createModel(input.text + 'x'.repeat(input.more), createConfigurations({}), { languages: [input.language] });
	const { viewModel } = createViewModel(model, input.options, createConfigurations({}));
	try {
		const end = model.getValueLength();
		const positionAt = (offset: number) => model.getPositionAt(offset === -1 ? end : offset);
		viewModel.setSelections('test', input.selections.map(([from, to]) => Selection.fromPositions(positionAt(from), positionAt(to))));
		viewModel.setCursorColumnSelectData({ isReal: input.isBlock, fromViewLineNumber: 1, fromViewVisualColumn: 0, toViewLineNumber: 1, toViewVisualColumn: 0 });
		CopyOptions.forceCopyWithSyntaxHighlighting = input.alwaysInColors;
		const { dataToCopy: { text, html }, metadata } = generateDataToCopyAndStoreInMemory(viewModel, undefined, false);
		// Nothing is copied. The browser empties the clipboard then, see port/notes/input.md.
		if (!input.options.emptySelectionClipboard && viewModel.getSelections().every(selection => selection.isEmpty())) {
			return null;
		}
		return [
			text.length,
			...(text.length < 100 ? [text] : []),
			typeof html === 'string',
			metadata.isFromEmptySelection,
			metadata.isBlock,
			metadata.multicursorText ?? null,
			metadata.mode,
		];
	} finally {
		CopyOptions.forceCopyWithSyntaxHighlighting = false;
		viewModel.dispose();
		model.dispose();
	}
}
