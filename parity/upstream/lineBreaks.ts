import { EditorOptions } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { FontInfo } from '../../upstream/src/vs/editor/common/config/fontInfo.js';
import { LineInjectedText } from '../../upstream/src/vs/editor/common/textModelEvents.js';
import { MonospaceLineBreaksComputerFactory } from '../../upstream/src/vs/editor/common/viewModel/monospaceLineBreaksComputer.js';

interface Input {
	before: string | null;
	after: string | null;
	half: number;
	full: number;
	tabSize: number;
	indent: number;
	keepAll: boolean;
	lineFeeds: boolean;
	twoCells: boolean;
	columns: number[];
	lines: { text: string; injected: [number, string, number | null][] }[];
}

/** Always without the breaks of before: with them upstream does not always come to the same breaks. */
export function lineBreaks(input: Input): unknown {
	const factory = new MonospaceLineBreaksComputerFactory(
		input.before ?? EditorOptions.wordWrapBreakBeforeCharacters.defaultValue,
		input.after ?? EditorOptions.wordWrapBreakAfterCharacters.defaultValue,
	);
	const fontInfo = {
		fontSize: input.half > 0 ? 14 : 0,
		typicalHalfwidthCharacterWidth: input.half,
		typicalFullwidthCharacterWidth: input.full,
	} as FontInfo;
	const injected = input.lines.map(({ text, injected }) => injected
		.map(([offset, content, widthInEm]) => new LineInjectedText(0, 1, 1 + offset, { content, widthInEm: widthInEm ?? undefined }, 0))
		.sort((a, b) => a.column - b.column));
	return input.columns.map(column => {
		const computer = factory.createLineBreaksComputer({
			getLineContent: line => input.lines[line - 1].text,
			getLineInjectedText: line => injected[line - 1],
		}, fontInfo, input.tabSize, column, input.indent, input.keepAll ? 'keepAll' : 'normal', input.lineFeeds, input.twoCells);
		[1, 2, 3].forEach(line => computer.addRequest(line, null));
		return computer.finalize().map(data => data && [
			data.breakOffsets,
			...data.breakOffsetsVisibleColumn.map(column => Math.round(column * 1e9)),
			data.wrappedTextIndentLength,
			...(data.injectionOffsets ?? []).map((offset, i) => [offset, data.injectionOptions![i].content]),
		]);
	});
}
