import 'dart:ui';

import 'package:donaco/donaco.dart' show BareFontInfo, CharWidthRequest;
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'font_style.dart';

/// Measures texts as they are drawn, for `FontMeasurements`.
///
/// Upstream measures 256 times the same text, since a browser may round the
/// width of an element.
List<double> readCharWidths(
  BareFontInfo font,
  List<CharWidthRequest> requests,
) => [
  for (final request in requests) _widthOf(request.text, request.styleIn(font)),
];

extension CharWidthRequestStyle on CharWidthRequest {
  /// How the text is drawn in [font].
  TextStyle styleIn(BareFontInfo font) =>
      font.toTextStyle(isBold: type == .bold, isItalic: type == .italic);
}

double _widthOf(String text, TextStyle style) {
  final builder = ParagraphBuilder(ParagraphStyle())
    ..pushStyle(style)
    ..addText(text);
  final paragraph = builder.build()
    ..layout(const ParagraphConstraints(width: .infinity));
  // The longest line leaves out the space at its end, this does not.
  final width = paragraph.maxIntrinsicWidth;
  paragraph.dispose();
  return withoutScaleError(width);
}

/// [width] as the font has it.
///
/// On Linux the engine measures 11.99998 for a character of 12 pixels, probably
/// because it scales a font by a rounded factor, see port/notes/view.md. One that
/// comes out wider would wrap a line in a view that is exactly as wide. Such an
/// error is below 0.0002, and a width that is not close to a thousandth stays as
/// it is.
/// Between two pieces of a line, which begin at their cells, it does not add up
/// to anything that can be seen.
@visibleForTesting
double withoutScaleError(double width) {
  final rounded = (width * 1000).roundToDouble() / 1000;
  return (width - rounded).abs() < 2e-4 ? rounded : width;
}
