import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';

import '../../../../platform/colors.dart';
import '../../view/view_part.dart';

/// Paints the lines from the top to the bottom that the option `rulers` asks for, behind
/// the text.
class Rulers(super.context) extends ViewPart {
  bool _hadRulers = false;

  @override
  bool get hasChanged => _hadRulers || _rulers.isNotEmpty;

  List<EditorRuler> get _rulers => context.configuration.options.get(.rulers);

  @override
  bool handleEvent(ViewEvent event) => switch (event) {
    ViewConfigurationChangedEvent() || ViewThemeChangedEvent() => true,
    // They go with the text to the side.
    ViewScrollChangedEvent(:final source) =>
      source.scrollLeftChanged && _rulers.isNotEmpty,
    _ => false,
  };

  @override
  void paint(Canvas canvas, Size size) {
    final rulers = _rulers;
    _hadRulers = rulers.isNotEmpty;
    final ComputedEditorOptions(:get) = context.configuration.options;
    final EditorLayoutInfo(:contentLeft, :height) = get(.layoutInfo);
    final FontInfo(:typicalHalfwidthCharacterWidth) = get(.fontInfo);
    final usual = context.theme.getColor(kEditorRuler);
    final start = contentLeft - context.viewLayout.currentScrollLeft;
    for (final EditorRuler(:column, :color) in rulers) {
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
