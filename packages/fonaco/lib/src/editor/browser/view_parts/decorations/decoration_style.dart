import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/widgets.dart' show EdgeInsets, IconData;

enum DecorationLineStyle { solid, dotted, dashed, doubled }

/// A line around a decoration, or at one of its sides.
@immutable
class const DecorationLine(
  final Color color, {
  final double width = 1,
  final DecorationLineStyle style = .solid,
}) {
  /// How many pixels of the screen it is wide: not more than asked for, but at
  /// least one, as a browser has it.
  int _pixelsAt(double pixelRatio) =>
      width <= 0 ? 0 : math.max(1, (width * pixelRatio).floor());

  @override
  bool operator ==(Object other) =>
      other is DecorationLine &&
      color == other.color &&
      width == other.width &&
      style == other.style;

  @override
  int get hashCode => Object.hash(color, width, style);
}

/// An icon in the middle of a decoration.
@immutable
class const DecorationIcon(
  final IconData icon, {

  /// Without one it has the color of the text.
  final Color? color,
  final double size = 16,
}) {
  @override
  bool operator ==(Object other) =>
      other is DecorationIcon &&
      icon == other.icon &&
      color == other.color &&
      size == other.size;

  @override
  int get hashCode => Object.hash(icon, color, size);
}

/// The arrow in the margin that folds lines, or shows those that are folded.
@immutable
class const FoldingArrow({
  required final bool isCollapsed,

  /// Without one it has the color of the text.
  final Color? color,
}) {
  /// It stands so much to the right of the middle.
  static const double _indent = 2;

  /// What is nearer to the numbers of the lines belongs to the signs of changed lines.
  static const double _spaceBefore = 4;

  /// In sixteenths of its size, like the lines below.
  static const double _clickableWidth = 10;
  static const double _strokeWidth = 0.87;
  static const _down = [Offset(3.4, 5.45), Offset(8, 9.95), Offset(12.6, 5.45)];
  static const _right = [Offset(6.4, 3.4), Offset(10.9, 8), Offset(6.4, 12.6)];

  static double _sizeFor(double fontSize) => 1.4 * fontSize;

  /// From where to where the mouse is on it, in a lane of this [width].
  static (double, double) extentIn(double width, {required double fontSize}) {
    final own = _sizeFor(fontSize) * _clickableWidth / 16;
    final left = math.max(0, (width - own) / 2);
    return (_indent + math.max(_spaceBefore, left), _indent + left + own);
  }

  /// Paints it in the middle of [box].
  void paint(
    Canvas canvas,
    Rect box, {
    required double fontSize,
    required Color color,
  }) {
    final scale = _sizeFor(fontSize) / 16;
    final origin = box.center + Offset(_indent - 8 * scale, -8 * scale);
    canvas.drawPath(
      Path()..addPolygon([
        for (final point in isCollapsed ? _right : _down)
          origin + point * scale,
      ], false),
      Paint()
        ..color = color
        ..style = .stroke
        ..strokeWidth = _strokeWidth * scale
        ..strokeCap = .round
        ..strokeJoin = .round,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FoldingArrow &&
      isCollapsed == other.isCollapsed &&
      color == other.color;

  @override
  int get hashCode => Object.hash(isCollapsed, color);
}

/// How the box looks that a decoration has behind the text or in the margin.
@immutable
class const DecorationStyle({
  final Color? background,
  final DecorationLine? left,
  final DecorationLine? top,
  final DecorationLine? right,
  final DecorationLine? bottom,

  /// Whether the lines at the sides make the box wider and higher, as with
  /// `box-sizing: content-box` in CSS. It begins at the same place.
  final bool hasLinesOutside = false,

  /// A line around the box, outside of it.
  final DecorationLine? outline,

  /// The color of the wavy line at the bottom, for errors and warnings.
  final Color? wave,

  /// The color of the three dots at the bottom left, for hints.
  final Color? dots,

  /// A color over the wave and the dots, but not over the lines.
  final Color? cover,

  /// The box is at least so wide.
  final double minWidth = 0,

  /// How wide the box is, however wide the range is.
  final double? width,
  final DecorationIcon? icon,

  /// Only between the number of a line and its text. The mouse is on the decoration
  /// only where this is.
  final FoldingArrow? arrow,

  /// Whether the [arrow] is also seen while the mouse is not over the margin.
  final bool showsArrowAlways = false,

  /// The look while what the user types does not come to the text, for a box behind the
  /// text. Without one it is always the same.
  final DecorationStyle? withoutFocus,
}) {
  /// With the same line at all sides.
  const new bordered(
    DecorationLine line, {
    Color? background,
    bool hasLinesOutside = false,
    double minWidth = 0,
  }) : this(
         background: background,
         left: line,
         top: line,
         right: line,
         bottom: line,
         hasLinesOutside: hasLinesOutside,
         minWidth: minWidth,
       );

  bool get _hasLines =>
      left != null || top != null || right != null || bottom != null;

  /// This look with what [other] adds to it. Where both say something, [other]
  /// counts, but lines lie inside of the box as soon as one of them wants that.
  DecorationStyle merge(DecorationStyle other) => DecorationStyle(
    background: other.background ?? background,
    left: other.left ?? left,
    top: other.top ?? top,
    right: other.right ?? right,
    bottom: other.bottom ?? bottom,
    hasLinesOutside: _hasLines && other._hasLines
        ? hasLinesOutside && other.hasLinesOutside
        : hasLinesOutside || other.hasLinesOutside,
    outline: other.outline ?? outline,
    wave: other.wave ?? wave,
    dots: other.dots ?? dots,
    cover: other.cover ?? cover,
    minWidth: math.max(minWidth, other.minWidth),
    width: other.width ?? width,
    icon: other.icon ?? icon,
    arrow: other.arrow ?? arrow,
    showsArrowAlways: showsArrowAlways || other.showsArrowAlways,
    withoutFocus: withoutFocus == null && other.withoutFocus == null
        ? null
        : (withoutFocus ?? this).merge(other.withoutFocus ?? other),
  );

  /// How wide the box is on a range that takes [rangeWidth].
  double widthOn(double rangeWidth, {required double pixelRatio}) => math.max(
    math.max(width ?? rangeWidth, minWidth),
    // The lines inside do not get narrower.
    hasLinesOutside ? 0 : _widthOfLines(pixelRatio),
  );

  /// Like [widthOn], with the lines that make the box wider.
  double fullWidthOn(double rangeWidth, {required double pixelRatio}) =>
      widthOn(rangeWidth, pixelRatio: pixelRatio) +
      widthOfLinesOutside(pixelRatio: pixelRatio);

  /// How much wider than its box the lines make it.
  double widthOfLinesOutside({required double pixelRatio}) =>
      hasLinesOutside ? _widthOfLines(pixelRatio) : 0;

  double _widthOfLines(double pixelRatio) =>
      ((left?._pixelsAt(pixelRatio) ?? 0) +
          (right?._pixelsAt(pixelRatio) ?? 0)) /
      pixelRatio;

  /// Paints the look of a decoration that takes [box], whose edges are whole
  /// pixels of the screen. The icon is left to who paints decorations.
  ///
  /// With [keepsBox] the lines lie inside, whatever [hasLinesOutside] says.
  void paint(
    Canvas canvas,
    Rect box, {
    required double pixelRatio,
    bool keepsBox = false,
  }) {
    final sides = _Sides(
      left: left,
      top: top,
      right: right,
      bottom: bottom,
      pixelRatio: pixelRatio,
    );
    final outer = hasLinesOutside && !keepsBox
        ? box.topLeft & sides.inflate(box).size
        : sides.expandToHold(box);
    if (background case final color?) {
      canvas.drawRect(outer, Paint()..color = color);
    }
    // They lie inside of the lines.
    final inner = sides.deflate(outer);
    if (!inner.isEmpty) {
      if (wave case final color?) {
        _paintWave(canvas, inner, color);
      }
      if (dots case final color?) {
        _paintDots(canvas, inner, color);
      }
      if (cover case final color?) {
        canvas.drawRect(inner, Paint()..color = color);
      }
    }
    sides.paint(canvas, outer);
    if (outline case final line?) {
      final around = _Sides(
        left: line,
        top: line,
        right: line,
        bottom: line,
        pixelRatio: pixelRatio,
      );
      around.paint(canvas, around.inflate(outer));
    }
  }

  /// The wave repeats after so many pixels.
  static const double _waveLength = 6;
  static const double _waveHeight = 3;

  static void _paintWave(Canvas canvas, Rect box, Color color) {
    final shown = canvas.getLocalClipBounds().intersect(box);
    if (shown.isEmpty) {
      return;
    }
    final path = Path();
    final top = box.bottom - _waveHeight;
    final first = ((shown.left - box.left) / _waveLength).floor();
    final end = ((shown.right - box.left) / _waveLength).ceil();
    for (var i = first; i < end; i++) {
      final origin = Offset(box.left + i * _waveLength, top);
      for (final shape in _waveShapes) {
        path.addPolygon([for (final point in shape) origin + point], true);
      }
    }
    canvas
      ..save()
      ..clipRect(box)
      ..drawPath(path, Paint()..color = color)
      ..restore();
  }

  /// The picture that upstream repeats. All go round in the same direction, so
  /// that nothing is left out where two of them overlap.
  static const _waveShapes = [
    [Offset(4.1, 0), Offset(1.1, 3), Offset(2.5, 3), Offset(5.5, 0)],
    [Offset(4, 0), Offset(6, 2), Offset(6, 0.6), Offset(5.4, 0)],
    [Offset(0, 2), Offset(1, 3), Offset(2.4, 3), Offset(0, 0.6)],
  ];

  static void _paintDots(Canvas canvas, Rect box, Color color) {
    final paint = Paint()..color = color;
    canvas
      ..save()
      ..clipRect(box);
    for (final x in const [1, 5, 9]) {
      canvas.drawCircle(Offset(box.left + x, box.bottom - 2), 1, paint);
    }
    canvas.restore();
  }

  @override
  bool operator ==(Object other) =>
      other is DecorationStyle &&
      background == other.background &&
      left == other.left &&
      top == other.top &&
      right == other.right &&
      bottom == other.bottom &&
      hasLinesOutside == other.hasLinesOutside &&
      outline == other.outline &&
      wave == other.wave &&
      dots == other.dots &&
      cover == other.cover &&
      minWidth == other.minWidth &&
      width == other.width &&
      icon == other.icon &&
      arrow == other.arrow &&
      showsArrowAlways == other.showsArrowAlways &&
      withoutFocus == other.withoutFocus;

  @override
  int get hashCode => Object.hash(
    background,
    left,
    top,
    right,
    bottom,
    hasLinesOutside,
    outline,
    wave,
    dots,
    cover,
    minWidth,
    width,
    icon,
    arrow,
    showsArrowAlways,
    withoutFocus,
  );
}

/// The lines at the sides of a box, in whole pixels of the screen.
///
/// The styles look as in Chrome, but all dashes and small dots have sharp edges.
class const _Sides({
  required final DecorationLine? left,
  required final DecorationLine? top,
  required final DecorationLine? right,
  required final DecorationLine? bottom,
  required final double pixelRatio,
}) {
  double _widthOf(DecorationLine? line) =>
      (line?._pixelsAt(pixelRatio) ?? 0) / pixelRatio;

  EdgeInsets get _widths => EdgeInsets.fromLTRB(
    _widthOf(left),
    _widthOf(top),
    _widthOf(right),
    _widthOf(bottom),
  );

  Rect inflate(Rect box) => _widths.inflateRect(box);

  Rect deflate(Rect box) => _widths.deflateRect(box);

  /// [box], but not smaller than the lines inside of it, as in a browser. A box around
  /// nothing still shows them.
  Rect expandToHold(Rect box) {
    final Rect(:left, :top, :right, :bottom) = box;
    final EdgeInsets(:horizontal, :vertical) = _widths;
    return Rect.fromLTRB(
      left,
      top,
      math.max(right, left + horizontal),
      math.max(bottom, top + vertical),
    );
  }

  /// Paints them inside of [box].
  void paint(Canvas canvas, Rect box) {
    final shown = canvas.getLocalClipBounds().intersect(box);
    if (shown.isEmpty) {
      return;
    }
    // Those of one color are one shape, so that a corner is not painted twice.
    // Where two colors meet, the one at the left or right is in front.
    final paths = <Color, Path>{};
    for (final (line, side) in [
      (top, _Side.top),
      (bottom, _Side.bottom),
      (left, _Side.left),
      (right, _Side.right),
    ]) {
      if (line != null && line.width > 0) {
        final path = paths.remove(line.color) ?? Path();
        paths[line.color] = path;
        _addLine(path, line, side, box, shown);
      }
    }
    for (final MapEntry(key: color, value: path) in paths.entries) {
      canvas.drawPath(path, Paint()..color = color);
    }
  }

  void _addLine(
    Path path,
    DecorationLine line,
    _Side side,
    Rect box,
    Rect shown,
  ) {
    final width = line._pixelsAt(pixelRatio);
    final length = ((side.isAcross ? box.width : box.height) * pixelRatio)
        .round();

    /// Adds the part [from] a place along the line [to] another, and between two
    /// distances from the edge of the box, all in pixels of the screen.
    void add(
      num from,
      num to, {
      int start = 0,
      int? end,
      bool isRound = false,
    }) {
      final (near, far) = (start / pixelRatio, (end ?? width) / pixelRatio);
      final (first, last) = (from / pixelRatio, to / pixelRatio);
      final Rect(left: x, top: y, right: endX, bottom: endY) = box;
      final part = switch (side) {
        .left => Rect.fromLTRB(x + near, y + first, x + far, y + last),
        .right => Rect.fromLTRB(endX - far, y + first, endX - near, y + last),
        .top => Rect.fromLTRB(x + first, y + near, x + last, y + far),
        .bottom => Rect.fromLTRB(x + first, endY - far, x + last, endY - near),
      };
      isRound ? path.addOval(part) : path.addRect(part);
    }

    final dashes = switch (line.style) {
      .solid => null,
      // Under three pixels there is no room between its parts.
      .doubled => null,
      .dotted => _createDots(length, width),
      .dashed => _createDashes(length, width),
    };
    if (line.style == .doubled && width >= 3) {
      final part = _partOf(line);
      add(0, length, end: part);
      // The inner frame ends where those beside it have their inner line.
      final (before, after) = side.isAcross ? (left, right) : (top, bottom);
      add(
        _innerStartOf(before),
        length - _innerStartOf(after),
        start: width - part,
      );
    } else if (dashes == null) {
      add(0, length);
    } else {
      final (from, to) = side.isAcross
          ? (shown.left - box.left, shown.right - box.left)
          : (shown.top - box.top, shown.bottom - box.top);
      final isRound = line.style == .dotted && width > 3;
      for (final (start, end) in dashes.within(
        from * pixelRatio,
        to * pixelRatio,
      )) {
        // Only round ones have soft edges anyway.
        final shift = isRound ? 0 : start.round() - start;
        add(start + shift, end + shift, isRound: isRound);
      }
    }
  }

  /// How wide each of the two parts of a double line is: a third of it.
  int _partOf(DecorationLine line) => (line._pixelsAt(pixelRatio) / 3).round();

  /// Where the inner part of [line] begins, seen from the edge of the box.
  int _innerStartOf(DecorationLine? line) =>
      line == null || line.style != .doubled || line._pixelsAt(pixelRatio) < 3
      ? 0
      : line._pixelsAt(pixelRatio) - _partOf(line);
}

enum _Side(final bool isAcross) {
  left(false),
  top(true),
  right(false),
  bottom(true),
}

/// Pieces of a line, the last one at its end. All in pixels of the screen.
class const _Dashes({
  required final int total,
  required final int length,
  required final int count,

  /// How far apart they begin.
  required final double step,

  /// How much further those between the first and the last one begin.
  final int shift = 0,

  /// How much longer than the others the first and the last one are.
  final int firstGrowth = 0,
  final int lastGrowth = 0,
}) {
  /// From where to where those go that are seen between [from] and [to].
  Iterable<(double, double)> within(double from, double to) sync* {
    final end = math.min(count - 1, (to / step).ceil());
    for (var i = math.max(0, (from / step).floor()); i <= end; i++) {
      if (i == 0) {
        yield (0, length + firstGrowth.toDouble());
      } else if (i == count - 1) {
        yield (total - length - lastGrowth.toDouble(), total.toDouble());
      } else {
        final start = shift + i * step;
        yield (start, start + length);
      }
    }
  }
}

/// As many pieces of [length] as let the gaps differ least from [gap], or null if
/// there is no room for two. No gap is less than a pixel.
_Dashes? _fitDashes(int total, int length, int gap) {
  double gapWith(int count) =>
      count < 2 ? double.infinity : (total - count * length) / (count - 1);
  final fewer = (total + gap) ~/ (length + gap);
  final more = gapWith(fewer + 1);
  final count = more < 1 || (gapWith(fewer) - gap).abs() < (more - gap).abs()
      ? fewer
      : fewer + 1;
  return count < 2
      ? null
      : _Dashes(
          total: total,
          length: length,
          count: count,
          step: (total - length) / (count - 1),
        );
}

/// Dots as wide as the line, or null if there is no room for a gap.
_Dashes? _createDots(int total, int width) {
  if (width > 3) {
    return _fitDashes(total, width, width) ??
        _Dashes(total: total, length: width, count: 1, step: total.toDouble());
  }
  if (total <= 2 * width) {
    return null;
  }
  // The gaps are as wide as the dots. Chrome puts what does not come out even
  // beside the first and the last dot, or into them.
  final step = 2 * width;
  final toLast = total - width;
  final rest = toLast % step;
  final isLonger = rest == width && width.isOdd;
  final hasMore = rest >= width && !isLonger;
  return _Dashes(
    total: total,
    length: width,
    count: toLast ~/ step + (hasMore ? 2 : 1),
    step: step.toDouble(),
    shift: hasMore
        ? -1
        : rest > 0
        ? 1
        : 0,
    firstGrowth: isLonger ? 1 : 0,
    lastGrowth: isLonger && width == 3 ? 1 : 0,
  );
}

/// Dashes, or null if there is no room for a gap.
_Dashes? _createDashes(int total, int width) {
  final (length, gap) = width < 3 ? (3 * width, 2 * width) : (2 * width, width);
  if (total <= 2 * length) {
    return null;
  }
  // Two get shorter to leave some of the gap.
  final ratio = math.min(1, total / (2 * length + gap));
  return _fitDashes(total, (length * ratio).round(), gap);
}
