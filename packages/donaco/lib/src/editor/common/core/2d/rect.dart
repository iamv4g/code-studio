import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../../../../base/common/errors.dart';
import '../../../../base/common/js_number.dart';
import 'point.dart';
import 'size.dart';

@immutable
class Rect(
  final double left,
  final double top,
  final double right,
  final double bottom,
) {
  this {
    if (left > right) {
      throw BugIndicatingError(
        'Invalid arguments: Horizontally offset by '
        '${formatJsNumber(left - right)}',
      );
    }
    if (top > bottom) {
      throw BugIndicatingError(
        'Invalid arguments: Vertically offset by '
        '${formatJsNumber(top - bottom)}',
      );
    }
  }

  new fromPoint(Point point) : this(point.x, point.y, point.x, point.y);

  new fromPoints(Point topLeft, Point bottomRight)
    : this(topLeft.x, topLeft.y, bottomRight.x, bottomRight.y);

  new fromPointSize(Point point, Point size)
    : this(point.x, point.y, point.x + size.x, point.y + size.y);

  new fromLeftTopWidthHeight(
    double left,
    double top,
    double width,
    double height,
  ) : this(left, top, left + width, top + height);

  new fromRanges(PixelRange leftRight, PixelRange topBottom)
    : this(
        leftRight.start,
        topBottom.start,
        leftRight.endExclusive,
        topBottom.endExclusive,
      );

  /// The smallest rectangle that contains all [rects], of which there must be
  /// one at least.
  factory hull(List<Rect> rects) {
    var left = kMaxSafeInteger.toDouble();
    var top = kMaxSafeInteger.toDouble();
    var right = -kMaxSafeInteger.toDouble();
    var bottom = -kMaxSafeInteger.toDouble();

    for (final rect in rects) {
      left = math.min(left, rect.left);
      top = math.min(top, rect.top);
      right = math.max(right, rect.right);
      bottom = math.max(bottom, rect.bottom);
    }

    return Rect(left, top, right, bottom);
  }

  @override
  bool operator ==(Object other) =>
      other is Rect &&
      left == other.left &&
      top == other.top &&
      right == other.right &&
      bottom == other.bottom;

  @override
  int get hashCode => Object.hash(left, top, right, bottom);

  double get width => right - left;
  double get height => bottom - top;

  /// Moves the sides outwards. Sides are left out as in CSS: [right] defaults
  /// to [top], [bottom] to [top] and [left] to [right].
  Rect withMargin(double top, [double? right, double? bottom, double? left]) {
    right ??= top;
    bottom ??= top;
    left ??= right;
    return Rect(
      this.left - left,
      this.top - top,
      this.right + right,
      this.bottom + bottom,
    );
  }

  Rect intersectVertical(PixelRange range) {
    final newTop = math.max(top, range.start);
    final newBottom = math.min(bottom, range.endExclusive);
    return Rect(left, newTop, right, math.max(newTop, newBottom));
  }

  Rect intersectHorizontal(PixelRange range) {
    final newLeft = math.max(left, range.start);
    final newRight = math.min(right, range.endExclusive);
    return Rect(newLeft, top, math.max(newLeft, newRight), bottom);
  }

  @override
  String toString() {
    final [left, top, right, bottom] = [
      for (final side in [this.left, this.top, this.right, this.bottom])
        formatJsNumber(side),
    ];
    return 'Rect{($left,$top), ($right,$bottom)}';
  }

  /// Returns null if the rectangles do not even touch.
  Rect? intersect(Rect parent) {
    final left = math.max(this.left, parent.left);
    final right = math.min(this.right, parent.right);
    final top = math.max(this.top, parent.top);
    final bottom = math.min(this.bottom, parent.bottom);

    if (left > right || top > bottom) {
      return null;
    }

    return Rect(left, top, right, bottom);
  }

  Rect union(Rect other) => Rect(
    math.min(left, other.left),
    math.min(top, other.top),
    math.max(right, other.right),
    math.max(bottom, other.bottom),
  );

  bool containsRect(Rect other) =>
      left <= other.left &&
      top <= other.top &&
      right >= other.right &&
      bottom >= other.bottom;

  bool containsPoint(Point point) =>
      left <= point.x &&
      top <= point.y &&
      right >= point.x &&
      bottom >= point.y;

  /// Moves this rectangle into [parent]. One that is larger still sticks out.
  Rect moveToBeContainedIn(Rect parent) {
    final width = this.width;
    final height = this.height;

    var left = this.left;
    var top = this.top;

    if (left < parent.left) {
      left = parent.left;
    } else if (left + width > parent.right) {
      left = parent.right - width;
    }

    if (top < parent.top) {
      top = parent.top;
    } else if (top + height > parent.bottom) {
      top = parent.bottom - height;
    }

    return Rect(left, top, left + width, top + height);
  }

  Rect withWidth(double width) => Rect(left, top, left + width, bottom);

  Rect withHeight(double height) => Rect(left, top, right, top + height);

  Rect withTop(double top) => Rect(left, top, right, bottom);

  Rect withLeft(double left) => Rect(left, top, right, bottom);

  Rect translateX(double delta) =>
      Rect(left + delta, top, right + delta, bottom);

  Rect translateY(double delta) =>
      Rect(left, top + delta, right, bottom + delta);

  Rect translate(Point point) =>
      Rect(left + point.x, top + point.y, right + point.x, bottom + point.y);

  Rect deltaRight(double delta) => Rect(left, top, right + delta, bottom);

  Rect deltaTop(double delta) => Rect(left, top + delta, right, bottom);

  Rect deltaLeft(double delta) => Rect(left + delta, top, right, bottom);

  Rect deltaBottom(double delta) => Rect(left, top, right, bottom + delta);

  Point get leftBottom => Point(left, bottom);

  Point get rightBottom => Point(right, bottom);

  Point get leftTop => Point(left, top);

  Point get rightTop => Point(right, top);

  /// The CSS that places an element here.
  Map<String, String> toStyles() => {
    'position': 'absolute',
    'left': '${formatJsNumber(left)}px',
    'top': '${formatJsNumber(top)}px',
    'width': '${formatJsNumber(width)}px',
    'height': '${formatJsNumber(height)}px',
  };

  PixelRange get horizontalRange => PixelRange(left, right);

  PixelRange get verticalRange => PixelRange(top, bottom);

  Rect withHorizontalRange(PixelRange range) =>
      Rect(range.start, top, range.endExclusive, bottom);

  Rect withVerticalRange(PixelRange range) =>
      Rect(left, range.start, right, range.endExclusive);

  Size2D get size => Size2D(width, height);
}

/// A range of pixels, which can be fractions.
///
/// Upstream uses `OffsetRange` for them, which takes only integers here.
@immutable
class PixelRange(final double start, final double endExclusive) {
  this {
    if (start > endExclusive) {
      throw BugIndicatingError('Invalid range: $this');
    }
  }

  double get length => endExclusive - start;

  @override
  String toString() =>
      '[${formatJsNumber(start)}, ${formatJsNumber(endExclusive)})';

  @override
  bool operator ==(Object other) =>
      other is PixelRange &&
      start == other.start &&
      endExclusive == other.endExclusive;

  @override
  int get hashCode => Object.hash(start, endExclusive);
}
