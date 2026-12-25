import * as strings from '../../upstream/src/vs/base/common/strings.js';
import { MetadataConsts } from '../../upstream/src/vs/editor/common/encodedTokenAttributes.js';
import { StringBuilder } from '../../upstream/src/vs/editor/common/core/stringBuilder.js';
import { LanguageIdCodec } from '../../upstream/src/vs/editor/common/services/languagesRegistry.js';
import { LineTokens } from '../../upstream/src/vs/editor/common/tokens/lineTokens.js';
import { LineDecoration } from '../../upstream/src/vs/editor/common/viewLayout/lineDecorations.js';
import { RenderLineInput, renderViewLine } from '../../upstream/src/vs/editor/common/viewLayout/viewLineRenderer.js';
import { InlineDecorationType } from '../../upstream/src/vs/editor/common/viewModel/inlineDecorations.js';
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

const code = list(50, i => '  '.repeat(i % 5) + codeLines[i % 4]);
measureView('code', code);
measureView('code with white space', code, 'all');
measureView('code with decorations', code, 'none', true);
measureView('Vietnamese', list(50, () => vietnamese));
measureView('Chinese', list(50, () => chinese));
measureView('tabs inside', list(50, () => tabs));
measureView('lines of 10000 characters', list(50, () => 'word '.repeat(2000)));

function measureView(name: string, lines: string[], whitespace: 'none' | 'all' = 'none', hasDecorations = false): void {
	const codec = new LanguageIdCodec();
	const tokens = lines.map(line => {
		const data: number[] = [];
		// A token for each 6 characters
		for (let end = 6; end < line.length; end += 6) {
			data.push(end, (end % 7) << MetadataConsts.FOREGROUND_OFFSET);
		}
		data.push(line.length, 1 << MetadataConsts.FOREGROUND_OFFSET);
		return new LineTokens(new Uint32Array(data), line, codec);
	});
	const draw = (i: number, sb: StringBuilder) => {
		const decorations: LineDecoration[] = [];
		if (hasDecorations && lines[i].length > 20) {
			for (let start = 3; start < 20; start += 5) {
				decorations.push(new LineDecoration(start, start + 4, 'decoration', InlineDecorationType.Regular));
			}
		}
		return renderViewLine(new RenderLineInput(
			true, true, lines[i], false, strings.isBasicASCII(lines[i]), false, 0, tokens[i], decorations,
			4, 0, 7, 7, 7, 10000, whitespace, true, false, null, null, 14,
		), sb);
	};

	// The view has one builder for all lines.
	const sb = new StringBuilder(100000);
	const drawAll = () => {
		sb.reset();
		for (let i = 0; i < lines.length; i++) {
			draw(i, sb);
		}
		return sb.build().length;
	};
	check(name, drawAll());
	let sum = 0;
	measure(`${name}: HTML`, 1, () => {
		sum += drawAll();
	});
	measure(`${name}: parts`, 1, () => {
		sum += drawAll();
	});
	keep(sum);
}
