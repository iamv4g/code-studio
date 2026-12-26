import 'package:donaco/donaco.dart' show FontMeasurements;
import 'package:flutter/painting.dart' show PaintingBinding;

import 'char_width_reader.dart';

/// Measures fonts as Flutter draws them, and anew when it has got other ones:
/// when the application has loaded one, and on Windows also when the user has
/// installed one, of which the engines of the other systems do not tell.
///
/// One is enough for all editors of an application. It needs the binding of
/// Flutter.
class SystemFontMeasurements() extends FontMeasurements {
  this : super(readCharWidths) {
    PaintingBinding.instance.systemFonts.addListener(clearAllFontInfos);
  }

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(clearAllFontInfos);
    super.dispose();
  }
}
