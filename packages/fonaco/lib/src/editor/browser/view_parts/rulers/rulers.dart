import 'dart:ui';

import 'package:donaco/donaco.dart';

import '../../../../platform/colors.dart';
import '../../view/view_part.dart';

/// Paints the lines from the top to the bottom that the option `rulers` asks for, behind
/// the text.
///
/// It asks for no picture itself: the other parts of its layer do so for all that concerns
/// it, which are the options, the colors, and the place of the text at the side.
class Rulers(super.context) extends ViewPart {
  @override
  void paint(Canvas canvas, Size size) {
    final ComputedEditorOptions(:get) = context.configuration.options;
    final EditorLayoutInfo(:contentLeft, :height) = get(.layoutInfo);
    final FontInfo(:typicalHalfwidthCharacterWidth) = get(.fontInfo);
    final usual = context.theme.getColor(kEditorRuler);
    final start = contentLeft - context.viewLayout.currentScrollLeft;
    for (final EditorRuler(:column, :color) in get(.rulers)) {
      if ((color ?? usual)?.toUi() case final color?) {
        final left = start + column * typicalHalfwidthCharacterWidth;
        canvas.drawRect(
          snap(Rect.fromLTRB(left, 0, left, height.toDouble())).topLeft &
              Size(snapLine(1), height.toDouble()),
          Paint()..color = color,
        );
      }
    }
  }
}
