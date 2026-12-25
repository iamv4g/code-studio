import { IdentityCoordinatesConverter } from '../../upstream/src/vs/editor/common/coordinatesConverter.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { IModelDecoration, PositionAffinity } from '../../upstream/src/vs/editor/common/model.js';
import { ModelDecorationOptions } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { ModelLineProjectionData } from '../../upstream/src/vs/editor/common/modelLineProjectionData.js';
import { LineDecoration, LineDecorationsNormalizer } from '../../upstream/src/vs/editor/common/viewLayout/lineDecorations.js';
import { GlyphMarginLanesModel } from '../../upstream/src/vs/editor/common/viewModel/glyphLanesModel.js';
import { InjectedTextInlineDecorationsComputer, InlineDecoration, InlineDecorationType, InlineModelDecorationsComputer } from '../../upstream/src/vs/editor/common/viewModel/inlineDecorations.js';
import { OverviewRulerZone, OverviewZoneManager } from '../../upstream/src/vs/editor/common/viewModel/overviewZoneManager.js';
import { createConfigurations, createModel } from '../upstream/cursorSetup.js';
import { check, keep, measure } from './measure.js';

const text = '  const tổng = tính(các, giá, trị); // số lượng dòng ở đây';
const list = <T>(length: number, get: (i: number) => T) => Array.from({ length }, (_, i) => get(i));

measureDecorations();
measureLineDecorations();
measureProjection();
measureMargins();

function measureDecorations(): void {
	const model = createModel(list(50, () => text).join('\n'), createConfigurations({}));
	for (const count of [0, 50, 1000]) {
		const decorations = list(count, (i): IModelDecoration => ({
			id: `a;${i}`,
			ownerId: 0,
			range: new Range(1 + i % 50, 3 + i % 7, 1 + i % 50, 10 + i % 40),
			options: ModelDecorationOptions.createDynamic({
				description: 'test',
				isWholeLine: i % 4 === 0,
				inlineClassName: i % 4 === 0 ? null : 'inline',
				beforeContentClassName: i % 5 === 0 ? 'before' : null,
			}),
		}));
		const computer = new InlineModelDecorationsComputer({ getModelDecorations: () => decorations }, model, new IdentityCoordinatesConverter(model));
		const range = new Range(1, 1, 50, text.length + 1);
		let sum = 0;
		const run = () => {
			const result = computer.getDecorations(range, false, false);
			return result.decorations.length + result.inlineDecorations.reduce((sum, line) => sum + line.length, 0);
		};
		const name = `50 lines with ${count} decorations: `;
		check(name, run());
		measure(`${name}after a scroll`, 50, () => { sum += run(); });
		measure(`${name}after an edit`, 50, () => {
			computer.reset();
			sum += run();
		});
		keep(sum);
	}
}

function measureLineDecorations(): void {
	for (const count of [1, 8, 200]) {
		const decorations = list(count, i => new InlineDecoration(
			new Range(7, 1 + i * 13 % 50, 7, 3 + i * 13 % 50 + i % 9),
			`class${i % 5}`,
			i % 10 === 9 ? InlineDecorationType.Before : InlineDecorationType.Regular,
		));
		const run = () => LineDecorationsNormalizer.normalize(text, LineDecoration.filter(decorations, 7, 1, 60).sort(LineDecoration.compare));
		let sum = 0;
		const name = `segments of a line with ${count} decorations`;
		check(name, run().length);
		measure(name, 1, () => { sum += run().length; });
		keep(sum);
	}
}

function measureProjection(): void {
	for (const [lines, injected] of [[3, 0], [3, 3], [2000, 0], [2000, 200]]) {
		const length = lines * 80;
		const offsets = injected ? list(injected, i => i * Math.floor(length / injected)) : null;
		const options = injected ? list(injected, () => ({ content: ': số', inlineClassName: 'a' })) : null;
		const breakOffsets = list(lines, i => (i + 1) * 80 + (i + 1 === lines ? injected * 4 : 0));
		const data = new ModelLineProjectionData(offsets, options, breakOffsets, [], 4);
		const computer = new InjectedTextInlineDecorationsComputer({
			getInjectionOptions: () => options,
			getInjectionOffsets: () => offsets,
			getBreakOffsets: () => breakOffsets,
			getWrappedTextIndentLength: () => 4,
			getBaseViewLineNumber: () => 1,
		});
		const run = (i: number) => {
			let sum = 0;
			for (let j = 0; j < 100; j++) {
				const { outputLineIndex, outputOffset } = data.translateToOutputPosition((i + j) * 7919 % length, PositionAffinity.Left);
				const normalized = data.normalizeOutputPosition(outputLineIndex, outputOffset, PositionAffinity.None);
				sum += data.translateToInputOffset(normalized.outputLineIndex, normalized.outputOffset) + outputLineIndex;
			}
			return sum;
		};
		const name = `a line wrapped in ${lines} with ${injected} injected texts: `;
		check(name, run(0));
		let sum = 0;
		measure(`${name}a position there and back`, 100, i => { sum += run(i); });
		measure(`${name}decorations of the injected texts`, 1, () => { sum += computer.getInlineDecorations(1).length; });
		keep(sum);
	}
}

function measureMargins(): void {
	const lanes = new GlyphMarginLanesModel(100000);
	let sum = 0;
	const runLanes = () => {
		lanes.reset(100000);
		for (let i = 0; i < 100; i++) {
			const line = 500 + i % 50;
			lanes.push(1 + i % 3, new Range(line, 1, line + 1, 1));
		}
		let count = lanes.requiredLanes;
		for (let line = 500; line < 550; line++) {
			count += lanes.getLanesAtLine(line).length;
		}
		return count;
	};
	check('lanes', runLanes());
	measure('lanes of 50 lines in 100000', 1, () => { sum += runLanes(); });

	const zones = () => list(1000, i => new OverviewRulerZone(i * 7919 % 100000, i * 7919 % 100000 + i % 3, 0, `#00000${i % 5}`));
	const manager = new OverviewZoneManager(line => line * 19);
	manager.setDOMWidth(14);
	manager.setDOMHeight(900);
	manager.setLineHeight(19);
	manager.setOuterHeight(1900000);
	const runZones = () => {
		manager.setZones(zones());
		return manager.resolveColorZones().reduce((sum, zone) => sum + zone.from, 0);
	};
	check('zones', runZones());
	measure('1000 new zones', 1, () => { sum += runZones(); });
	measure('1000 zones in another height', 1, i => {
		manager.setDOMHeight(900 + i % 2);
		sum += manager.resolveColorZones().length;
	});
	keep(sum);
}
