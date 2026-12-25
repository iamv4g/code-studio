import { EditorOptions, WrappingIndent } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { FontInfo } from '../../upstream/src/vs/editor/common/config/fontInfo.js';
import { ModelLineProjectionData } from '../../upstream/src/vs/editor/common/modelLineProjectionData.js';
import { LineInjectedText } from '../../upstream/src/vs/editor/common/textModelEvents.js';
import { MonospaceLineBreaksComputerFactory } from '../../upstream/src/vs/editor/common/viewModel/monospaceLineBreaksComputer.js';
import { check, keep, measure } from './measure.js';

const list = <T>(length: number, get: (i: number) => T) => Array.from({ length }, (_, i) => get(i));

const codeLines = [
	'const value = compute(first, second);',
	'if (isVisible && !element.hidden) { return element.getBoundingClientRect().width + padding; }',
	'}',
	'// Computes the width of all parts that can be seen, without the ones that are folded away, and rounds it.',
];
const vietnamese = '  // Tính tổng số lượng dòng có thể nhìn thấy, trừ các dòng đã được gập lại, rồi làm tròn kết quả.';
const chinese = '  // 计算所有可见部分的宽度，不包括已折叠的部分，然后将结果四舍五入到最接近的整数，最后返回给调用者。';
const tabs = '\tcolumn\tof a table\twith tabs\tbetween the cells\tand more\tthan one line\tof the view';

const code = list(100000, i => '  '.repeat(i % 5) + codeLines[i % 4]);
measureLines('100000 lines of code', code);
measureLines('100 lines of code', code.slice(0, 100));
measureLines('10000 lines in Vietnamese', list(10000, () => vietnamese));
measureLines('10000 lines in Chinese', list(10000, () => chinese));
measureLines('10000 lines with tabs inside', list(10000, () => tabs));
measureLines('1 line of 1000000 characters', [code.join('').substring(0, 1000000)]);
measureLines('10000 lines with injected text', list(10000, () => codeLines[1]), [5, 20, 60].map(column => new LineInjectedText(0, 1, column, { content: ': number' }, 0)));

function measureLines(name: string, lines: string[], injected: LineInjectedText[] = []): void {
	const factory = new MonospaceLineBreaksComputerFactory(EditorOptions.wordWrapBreakBeforeCharacters.defaultValue, EditorOptions.wordWrapBreakAfterCharacters.defaultValue);
	const fontInfo = { fontSize: 14, typicalHalfwidthCharacterWidth: 7, typicalFullwidthCharacterWidth: 14 } as FontInfo;
	const run = (width: number, previous: (ModelLineProjectionData | null)[] | null) => {
		const computer = factory.createLineBreaksComputer({
			getLineContent: line => lines[line - 1],
			// The view model gives an empty list. With null upstream begins from the old breaks.
			getLineInjectedText: () => previous ? null : injected,
		}, fontInfo, 4, width, WrappingIndent.Same, 'normal', false, false);
		for (let i = 0; i < lines.length; i++) {
			computer.addRequest(i + 1, previous && previous[i]);
		}
		return computer.finalize();
	};
	const count = (breaks: (ModelLineProjectionData | null)[]) => breaks.reduce((sum, line) => sum + (line ? line.getOutputLineCount() : 1), 0);

	const results = [run(80, null), run(70, null)];
	check(name, results.map(count).join(' '));
	let sum = 0;
	measure(`${name}: wrap anew`, lines.length, i => {
		sum += run(i % 2 === 0 ? 80 : 70, null).length;
	});
	if (!injected.length) {
		measure(`${name}: wrap from the old breaks`, lines.length, i => {
			sum += run(i % 2 === 0 ? 80 : 70, results[i % 2 === 0 ? 1 : 0]).length;
		});
	}
	keep(sum);
}
