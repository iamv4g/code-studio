import 'package:meta/meta.dart';

import '../../../../base/common/js_number.dart';

@immutable
class const Point(final double x, final double y) {
  @override
  bool operator ==(Object other) =>
      other is Point && x == other.x && y == other.y;

  @override
  int get hashCode => Object.hash(x, y);

  Point add(Point other) => Point(x + other.x, y + other.y);

  Point deltaX(double delta) => Point(x + delta, y);

  Point deltaY(double delta) => Point(x, y + delta);

  @override
  String toString() => '(${formatJsNumber(x)},${formatJsNumber(y)})';

  Point subtract(Point other) => Point(x - other.x, y - other.y);

  Point scale(double factor) => Point(x * factor, y * factor);

  Point mapComponents(double Function(double value) map) =>
      Point(map(x), map(y));

  bool get isZero => x == 0 && y == 0;

  /// Moves both components by [threshold] towards 0, but not beyond.
  Point withThreshold(double threshold) => mapComponents(
    (axisVal) => switch (axisVal) {
      _ when axisVal > threshold => axisVal - threshold,
      _ when axisVal < -threshold => axisVal + threshold,
      _ => 0,
    },
  );
}
