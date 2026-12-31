import 'dart:ui';

extension PaintedBaseline on Paragraph {
  /// How far below its top the engine paints the baseline of the first line.
  ///
  /// That is a whole point, although [alphabeticBaseline] has the part behind the
  /// comma: `TextLine::buildTextBlob` of Skia's `skparagraph` rounds it, and all
  /// platforms use that. To put a text on a line take this one, or it stands up to
  /// half a point beside it.
  double get paintedBaseline => alphabeticBaseline.roundToDouble();
}
