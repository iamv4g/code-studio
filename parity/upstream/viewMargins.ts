import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { GlyphMarginLanesModel } from '../../upstream/src/vs/editor/common/viewModel/glyphLanesModel.js';
import { OverviewRulerZone, OverviewZoneManager } from '../../upstream/src/vs/editor/common/viewModel/overviewZoneManager.js';

interface LaneOperation {
	maxLine: number | null;
	lane: number;
	persist: boolean;
	from: number;
	length: number;
}

export function glyphLanes(input: { maxLine: number; operations: LaneOperation[] }): unknown {
	let maxLine = input.maxLine;
	const model = new GlyphMarginLanesModel(maxLine);
	const describe = () => [
		model.requiredLanes,
		...Array.from({ length: maxLine + 1 }, (_, line) => model.getLanesAtLine(line).map(lane => lane - 1)),
	];
	return [describe(), ...input.operations.map(operation => {
		if (operation.maxLine !== null) {
			model.reset(maxLine = operation.maxLine);
		} else {
			const from = operation.from % (maxLine + 1);
			model.push(operation.lane + 1, new Range(from, 1, Math.min(from + operation.length, maxLine), 1), operation.persist);
		}
		return describe();
	})];
}

interface ZoneOperation {
	kind: string;
	value: number;
	zones: [number, number, number, string][];
}

export function overviewZones(operations: ZoneOperation[]): unknown {
	let step = 0;
	const manager = new OverviewZoneManager(line => 10 * line + step);
	return operations.map(({ kind, value, zones }) => {
		step++;
		let changed: boolean | null = null;
		switch (kind) {
			case 'zones':
				manager.setZones(zones.map(([start, length, height, color]) => new OverviewRulerZone(start, start + length, height, color)));
				break;
			case 'lineHeight': changed = manager.setLineHeight(value); break;
			case 'pixelRatio': manager.setPixelRatio(value); break;
			case 'domWidth': changed = manager.setDOMWidth(value); break;
			case 'domHeight': changed = manager.setDOMHeight(value); break;
			default: changed = manager.setOuterHeight(value);
		}
		return [
			changed,
			...manager.resolveColorZones().map(({ from, to, colorId }) => [from, to, colorId, manager.getId2Color()[colorId]]),
			manager.getDOMWidth(),
			manager.getDOMHeight(),
			manager.getOuterHeight(),
			manager.getCanvasWidth(),
			manager.getCanvasHeight(),
		];
	});
}
