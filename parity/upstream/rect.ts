import { Point } from '../../upstream/src/vs/editor/common/core/2d/point.js';
import { Rect } from '../../upstream/src/vs/editor/common/core/2d/rect.js';
import { Size2D } from '../../upstream/src/vs/editor/common/core/2d/size.js';
import { OffsetRange } from '../../upstream/src/vs/editor/common/core/ranges/offsetRange.js';
import { attempt } from './attempt.js';

type Sides = [number, number, number, number];

interface Input {
	a: Sides;
	b: Sides;
	ends: Sides;
	rects: Sides[];
	p: [number, number];
	q: [number, number];
	delta: number;
}

export function rect({ a: sidesA, b: sidesB, ends, rects, p: pair, q: otherPair, delta }: Input): unknown {
	const a = Rect.fromLeftTopRightBottom(...sidesA);
	const b = new Rect(...sidesB);
	const p = new Point(...pair);
	const q = new Point(...otherPair);
	return [
		runPoint(p, q, delta),
		runSize(new Size2D(...pair), new Size2D(...otherPair), delta),
		[a.left, a.top, a.right, a.bottom],
		a.toString(),
		a.width,
		a.height,
		attempt(() => new Rect(...ends).toString()),
		Rect.fromPoint(p).toString(),
		attempt(() => Rect.fromPoints(p, q).toString()),
		attempt(() => Rect.fromPointSize(p, q).toString()),
		attempt(() => Rect.fromLeftTopWidthHeight(...ends).toString()),
		Rect.fromRanges(a.getHorizontalRange(), b.getVerticalRange()).toString(),
		attempt(() => Rect.hull(rects.map(sides => new Rect(...sides))).toString()),
		attempt(() => a.withMargin(delta).toString()),
		attempt(() => a.withMargin(...pair).toString()),
		attempt(() => a.withMargin(...ends).toString()),
		a.intersectVertical(b.getVerticalRange()).toString(),
		a.intersectHorizontal(b.getHorizontalRange()).toString(),
		a.intersect(b)?.toString() ?? null,
		a.union(b).toString(),
		a.containsRect(b),
		a.containsPoint(p),
		a.moveToBeContainedIn(b).toString(),
		attempt(() => a.withWidth(delta).toString()),
		attempt(() => a.withHeight(delta).toString()),
		attempt(() => a.withTop(delta).toString()),
		attempt(() => a.withLeft(delta).toString()),
		a.translateX(delta).toString(),
		a.translateY(delta).toString(),
		a.translate(p).toString(),
		attempt(() => a.deltaRight(delta).toString()),
		attempt(() => a.deltaTop(delta).toString()),
		attempt(() => a.deltaLeft(delta).toString()),
		attempt(() => a.deltaBottom(delta).toString()),
		a.getLeftBottom().toString(),
		a.getRightBottom().toString(),
		a.getLeftTop().toString(),
		a.getRightTop().toString(),
		a.toStyles(),
		a.getHorizontalRange().toString(),
		a.getHorizontalRange().length,
		a.getVerticalRange().toString(),
		a.withHorizontalRange(b.getHorizontalRange()).toString(),
		a.withVerticalRange(b.getVerticalRange()).toString(),
		a.getSize().toString(),
		attempt(() => new OffsetRange(...pair).toString()),
	];
}

function runPoint(p: Point, q: Point, delta: number): unknown {
	return [
		p.toString(),
		Point.equals(p, q),
		p.add(q).toString(),
		p.deltaX(delta).toString(),
		p.deltaY(delta).toString(),
		p.subtract(q).toString(),
		p.scale(delta).toString(),
		p.mapComponents(value => value * value).toString(),
		p.isZero(),
		p.withThreshold(delta).toString(),
	];
}

function runSize(s: Size2D, t: Size2D, delta: number): unknown {
	return [
		s.toString(),
		Size2D.equals(s, t),
		s.add(t).toString(),
		s.deltaX(delta).toString(),
		s.deltaY(delta).toString(),
		s.subtract(t).toString(),
		s.scale(delta).toString(),
		s.scaleWidth(delta).toString(),
		s.mapComponents(value => value * value).toString(),
		s.isZero(),
		s.transpose().toString(),
		s.toDimension(),
	];
}
