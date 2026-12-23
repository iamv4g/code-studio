import 'package:meta/meta.dart';

import '../../../../base/common/js_number.dart';
import 'dimension.dart';

@immutable
class const Size2D(final double width, final double height) {
  @override
  bool operator ==(Object other) =>
      other is Size2D && width == other.width && height == other.height;

  @override
  int get hashCode => Object.hash(width, height);

  Size2D add(Size2D other) =>
      Size2D(width + other.width, height + other.height);

  Size2D deltaX(double delta) => Size2D(width + delta, height);

  Size2D deltaY(double delta) => Size2D(width, height + delta);

  @override
  String toString() => '(${formatJsNumber(width)},${formatJsNumber(height)})';

  Size2D subtract(Size2D other) =>
      Size2D(width - other.width, height - other.height);

  Size2D scale(double factor) => Size2D(width * factor, height * factor);

  Size2D scaleWidth(double factor) => Size2D(width * factor, height);

  Size2D mapComponents(double Function(double value) map) =>
      Size2D(map(width), map(height));

  bool get isZero => width == 0 && height == 0;

  Size2D transpose() => Size2D(height, width);

  Dimension toDimension() => Dimension(width, height);
}
