import { Position } from '../../upstream/src/vs/editor/common/core/position.js';

export function position([al, ac, bl, bc, dl, dc, omit]: number[]): unknown {
	const a = new Position(al, ac);
	const b = new Position(bl, bc);
	const left = omit & 1 ? null : a;
	const right = omit & 2 ? null : b;
	const changed = a.with(left?.lineNumber, right?.column);
	return [
		changed,
		changed === a,
		a.delta(dl, dc),
		a.delta(dl),
		a.delta(),
		a.equals(b),
		Position.equals(left, right),
		a.isBefore(b),
		Position.isBefore(b, a),
		a.isBeforeOrEqual(b),
		Position.isBeforeOrEqual(b, a),
		Position.compare(a, b),
		a.clone(),
		a.clone() === a,
		a.toString(),
		Position.lift(a),
		Position.lift(a) === a,
		Position.isIPosition(left),
		Position.isIPosition('text'),
	];
}
