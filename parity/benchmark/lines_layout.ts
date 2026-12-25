import { CustomLineHeightData } from '../../upstream/src/vs/editor/common/viewLayout/lineHeights.js';
import { LinesLayout } from '../../upstream/src/vs/editor/common/viewLayout/linesLayout.js';
import { check, keep, measure } from './measure.js';

const lineCount = 100000;
const list = <T>(length: number, get: (i: number) => T) => Array.from({ length }, (_, i) => get(i));

measureFile('plain lines', 0, 0);
measureFile('a height on every 100th line', 1000, 0);
measureFile('a space after every 100th line', 0, 1000);
measureFile('both', 1000, 1000);
measureFile('a height on every 10th line', 10000, 0);
measureOpening('open with 1000 heights', list(1000, i => heightOf(i, 100 * i + 50, 100 * i + 50)));
measureOpening('open with a height on all lines', [heightOf(0, 1, lineCount)]);

function heightOf(id: number, from: number, to: number): CustomLineHeightData {
	return new CustomLineHeightData(`d${id}`, from, to, 30);
}

function create(heights: CustomLineHeightData[]): LinesLayout {
	return new LinesLayout(lineCount, 20, 0, 0, heights);
}

function scrollTo(layout: LinesLayout, top: number): number {
	const data = layout.getLinesViewportData(top, top + 1000);
	return data.startLineNumber + data.relativeVerticalOffset.length;
}

function measureFile(name: string, heights: number, spaces: number): void {
	const layout = create(list(heights, i => {
		const line = lineCount / heights * i + lineCount / heights / 2;
		return heightOf(i, line, line);
	}));
	layout.changeWhitespace(accessor => {
		for (let i = 0; i < spaces; i++) {
			accessor.insertWhitespace(lineCount / spaces * i + 10, 0, 50, 0);
		}
	});
	const height = layout.getLinesTotalHeight();
	check(name, `${height} ${scrollTo(layout, Math.floor(height / 2))}`);

	let sum = 0;
	measure(`${name}: scroll`, 1, i => {
		sum += scrollTo(layout, i * 7919 % height);
	});
	measure(`${name}: a line comes and goes`, 2, () => {
		layout.onLinesInserted(50001, 50001);
		sum += scrollTo(layout, Math.floor(height / 2)) + layout.getLinesTotalHeight();
		layout.onLinesDeleted(50001, 50001);
		sum += scrollTo(layout, Math.floor(height / 2)) + layout.getLinesTotalHeight();
	});
	keep(sum);
}

function measureOpening(name: string, heights: CustomLineHeightData[]): void {
	check(name, create(heights).getLinesTotalHeight());
	let sum = 0;
	measure(name, 1, () => { sum += create(heights).getLinesTotalHeight(); });
	keep(sum);
}
