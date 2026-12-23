import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { RangeMapping, SingleRangeMapping } from '../../upstream/src/vs/editor/common/core/ranges/rangeMapping.js';

type Ends = [number, number, number, number];

export function rangeMapping({ mappings, range }: { mappings: [Ends, Ends][]; range: Ends }): unknown {
	const mapping = new RangeMapping(mappings.map(([original, modified]) => new SingleRangeMapping(new Range(...original), new Range(...modified))));
	return [mapping, mapping.reverse()].flatMap(mapping => {
		const positions: unknown[] = [];
		for (let line = 1; line < 5; line++) {
			for (let column = 1; column < 6; column++) {
				const result = mapping.mapPosition(new Position(line, column));
				positions.push([result.position?.toString() ?? null, result.range?.toString() ?? null]);
			}
		}
		return [
			mapping.mappings.map(single => single.toString()),
			...positions,
			mapping.mapRange(new Range(...range)).toString(),
		];
	});
}
