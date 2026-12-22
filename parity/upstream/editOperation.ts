import { EditOperation } from '../../upstream/src/vs/editor/common/core/editOperation.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';

export function editOperation([a, b, c, d, text]: [number, number, number, number, string | null]): unknown {
	const range = new Range(a, b, c, d);
	return [
		EditOperation.insert(new Position(a, b), text ?? 'none'),
		EditOperation.delete(range),
		EditOperation.replace(range, text),
		EditOperation.replaceMove(range, text),
	].flatMap(operation => [
		operation.range,
		operation.range === range,
		operation.text,
		operation.forceMoveMarkers ?? null,
	]);
}
