import 'dart:ui';

import 'package:donaco/donaco.dart';

/// A color of a theme as Flutter draws it.
extension EditorColorToUi on EditorColor {
  Color toUi() => Color.fromRGBO(rgba.r, rgba.g, rgba.b, rgba.a);
}
