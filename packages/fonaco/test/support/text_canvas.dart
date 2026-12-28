import 'dart:typed_data';
import 'dart:ui';

import 'package:fonaco/src/editor/browser/view_parts/view_lines/line_text.dart';

/// A canvas that keeps the texts apart and paints the rest on [_canvas], if there
/// is one.
class TextCanvas([final Canvas? _canvas]) implements Canvas {
  /// Each with where it is painted.
  final List<(Paragraph, Offset)> paragraphs = [];

  @override
  int getSaveCount() => _canvas?.getSaveCount() ?? 1;

  @override
  void save() => _canvas?.save();

  @override
  void restore() => _canvas?.restore();

  @override
  void restoreToCount(int count) => _canvas?.restoreToCount(count);

  /// Everything without another canvas, as nothing is painted then.
  @override
  Rect getLocalClipBounds() => _canvas?.getLocalClipBounds() ?? .largest;

  @override
  void clipRect(
    Rect rect, {
    ClipOp clipOp = .intersect,
    bool doAntiAlias = true,
  }) => _canvas?.clipRect(rect, clipOp: clipOp, doAntiAlias: doAntiAlias);

  @override
  void drawRect(Rect rect, Paint paint) => _canvas?.drawRect(rect, paint);

  @override
  void drawPath(Path path, Paint paint) => _canvas?.drawPath(path, paint);

  @override
  void drawParagraph(Paragraph paragraph, Offset offset) =>
      paragraphs.add((paragraph, offset));

  /// What else is painted has to be written above.
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// Keeps the signs for spaces and tabs, which have [color], and the guides, which
/// have one of [guideColors], with the lines that have one of [rulerColors], and
/// paints the rest.
class SignCanvas(
  Canvas super._canvas,
  final Color color, {
  Iterable<Color> guideColors = const [],
  Iterable<Color> rulerColors = const [],
}) extends TextCanvas {
  final Set<int> _guideColors = {for (final it in guideColors) it.toARGB32()};

  final Set<int> _rulerColors = {for (final it in rulerColors) it.toARGB32()};

  /// The lines of the option `rulers`.
  final List<(Rect, Color)> rulers = [];

  /// The lines of the guides.
  final List<(Rect, Color)> guides = [];

  @override
  void drawRect(Rect rect, Paint paint) {
    if (_guideColors.contains(paint.color.toARGB32())) {
      guides.add((rect, paint.color));
    } else if (_rulerColors.contains(paint.color.toARGB32())) {
      rulers.add((rect, paint.color));
    } else {
      super.drawRect(rect, paint);
    }
  }

  /// The middle of each.
  final List<Offset> dots = [];

  /// Of each call, which paints many dots.
  final List<Paint> dotPaints = [];

  /// The middle of the left side of each.
  final List<Offset> arrows = [];

  /// Each where it is painted.
  final List<Path> arrowShapes = [];

  @override
  void translate(double dx, double dy) => _canvas!.translate(dx, dy);

  @override
  void scale(double sx, [double? sy]) => _canvas!.scale(sx, sy);

  @override
  void clipPath(Path path, {bool doAntiAlias = true}) =>
      _canvas!.clipPath(path, doAntiAlias: doAntiAlias);

  @override
  void drawRRect(RRect rrect, Paint paint) => _canvas!.drawRRect(rrect, paint);

  @override
  void drawCircle(Offset c, double radius, Paint paint) =>
      _canvas!.drawCircle(c, radius, paint);

  @override
  void drawPath(Path path, Paint paint) {
    if (paint.color.toARGB32() != color.toARGB32()) {
      super.drawPath(path, paint);
      return;
    }
    final transform = _canvas!.getTransform();
    arrows.add(Offset(transform[12], transform[13]));
    arrowShapes.add(path.transform(transform));
  }

  @override
  void drawRawPoints(PointMode pointMode, Float32List points, Paint paint) {
    dotPaints.add(paint);
    for (var i = 0; i < points.length; i += 2) {
      dots.add(Offset(points[i], points[i + 1]));
    }
  }
}

/// The text of what [labels] paint, as a paragraph does not tell its own.
Map<Paragraph, String> textsOf(Map<LineLabel, String> labels) => {
  for (final MapEntry(key: label, value: text) in labels.entries)
    () {
      final canvas = TextCanvas();
      label.paint(canvas, .zero, lineHeight: 0);
      return canvas.paragraphs.single.$1;
    }(): text,
};
