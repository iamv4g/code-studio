import 'package:donaco/src/editor/common/core/2d/point.dart';
import 'package:donaco/src/editor/common/core/2d/rect.dart';
import 'package:donaco/src/editor/common/core/2d/size.dart';

import '../scenario.dart';

/// Covers every member of the files in `core/2d`.
class RectScenario extends Scenario {
  const RectScenario();

  @override
  String get name => 'rect';

  @override
  Object? generate(Rng rng) => {
    'a': _rect(rng),
    'b': _rect(rng),
    'ends': [for (var i = 0; i < 4; i++) _pixels(rng)],
    'rects': [for (var i = rng.below(4); i > 0; i--) _rect(rng)],
    'p': [_pixels(rng), _pixels(rng)],
    'q': [_pixels(rng), _pixels(rng)],
    'delta': _pixels(rng),
  };

  /// Quarters of a pixel, mostly whole and near 0.
  static double _pixels(Rng rng) => rng.below(3) == 0
      ? (rng.below(48) - 16) / 4
      : (rng.below(12) - 4).toDouble();

  static List<double> _rect(Rng rng) {
    final left = _pixels(rng);
    final top = _pixels(rng);
    return [left, top, left + rng.below(24) / 4, top + rng.below(24) / 4];
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    // A whole number is an integer after the trip through JSON.
    List<double> numbers(Object? list) => [
      for (final value in list! as List<Object?>) (value! as num).toDouble(),
    ];
    Rect rect(Object? sides) {
      final [left, top, right, bottom] = numbers(sides);
      return Rect(left, top, right, bottom);
    }

    final a = rect(input['a']);
    final b = rect(input['b']);
    final [p0, p1] = numbers(input['p']);
    final [q0, q1] = numbers(input['q']);
    final [e0, e1, e2, e3] = numbers(input['ends']);
    final delta = (input['delta']! as num).toDouble();
    final p = Point(p0, p1);
    final q = Point(q0, q1);
    return [
      _runPoint(p, q, delta),
      _runSize(Size2D(p0, p1), Size2D(q0, q1), delta),
      [a.left, a.top, a.right, a.bottom],
      a.toString(),
      a.width,
      a.height,
      attempt(() => Rect(e0, e1, e2, e3).toString()),
      Rect.fromPoint(p).toString(),
      attempt(() => Rect.fromPoints(p, q).toString()),
      attempt(() => Rect.fromPointSize(p, q).toString()),
      attempt(() => Rect.fromLeftTopWidthHeight(e0, e1, e2, e3).toString()),
      Rect.fromRanges(a.horizontalRange, b.verticalRange).toString(),
      attempt(
        () => Rect.hull([
          for (final sides in input['rects']! as List<Object?>) rect(sides),
        ]).toString(),
      ),
      attempt(() => a.withMargin(delta).toString()),
      attempt(() => a.withMargin(p0, p1).toString()),
      attempt(() => a.withMargin(e0, e1, e2, e3).toString()),
      a.intersectVertical(b.verticalRange).toString(),
      a.intersectHorizontal(b.horizontalRange).toString(),
      a.intersect(b)?.toString(),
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
      a.leftBottom.toString(),
      a.rightBottom.toString(),
      a.leftTop.toString(),
      a.rightTop.toString(),
      a.toStyles(),
      a.horizontalRange.toString(),
      a.horizontalRange.length,
      a.verticalRange.toString(),
      a.withHorizontalRange(b.horizontalRange).toString(),
      a.withVerticalRange(b.verticalRange).toString(),
      a.size.toString(),
      attempt(() => PixelRange(p0, p1).toString()),
    ];
  }

  static Object _runPoint(Point p, Point q, double delta) => [
    p.toString(),
    p == q,
    p.add(q).toString(),
    p.deltaX(delta).toString(),
    p.deltaY(delta).toString(),
    p.subtract(q).toString(),
    p.scale(delta).toString(),
    p.mapComponents((value) => value * value).toString(),
    p.isZero,
    p.withThreshold(delta).toString(),
  ];

  static Object _runSize(Size2D s, Size2D t, double delta) => [
    s.toString(),
    s == t,
    s.add(t).toString(),
    s.deltaX(delta).toString(),
    s.deltaY(delta).toString(),
    s.subtract(t).toString(),
    s.scale(delta).toString(),
    s.scaleWidth(delta).toString(),
    s.mapComponents((value) => value * value).toString(),
    s.isZero,
    s.transpose().toString(),
    switch (s.toDimension()) {
      final dimension => {'width': dimension.width, 'height': dimension.height},
    },
  ];
}
