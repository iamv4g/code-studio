import 'dart:ui';

import 'package:fonaco/src/editor/browser/view_parts/line_numbers/line_numbers.dart';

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

/// The text of what [numbers] paints, as a paragraph does not tell its own.
Map<Paragraph, String> textsOf(LineNumbersOverlay numbers) => {
  for (final MapEntry(key: label, value: text) in numbers.texts.entries)
    () {
      final canvas = TextCanvas();
      label.paint(canvas, .zero, lineHeight: 0);
      return canvas.paragraphs.single.$1;
    }(): text,
};
