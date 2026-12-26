import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';

import '../../../../platform/colors.dart';
import '../../view/view_part.dart';

/// The background left of the text, on which the numbers of the lines stand.
class Margin(super.context) extends ViewPart {
  @override
  bool handleEvent(ViewEvent event) =>
      event is ViewConfigurationChangedEvent || event is ViewThemeChangedEvent;

  @override
  void paint(Canvas canvas, Size size) {
    final EditorTheme(:getColor) = context.theme;
    final color = getColor(kEditorGutter);
    // Mostly it has the color that is there already.
    if (color == null ||
        color == getColor(kEditorBackground) && color.isOpaque) {
      return;
    }
    final EditorLayoutInfo(:contentLeft, :height) = context
        .configuration
        .options
        .get(.layoutInfo);
    canvas.drawRect(
      snap(Rect.fromLTWH(0, 0, contentLeft.toDouble(), height.toDouble())),
      Paint()..color = color.toUi(),
    );
  }
}
