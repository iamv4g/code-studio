import 'dart:ui';

import 'package:donaco/donaco.dart' show BareFontInfo, CharWidthRequest;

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
  return width;
}
