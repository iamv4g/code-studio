import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';

import '../../../../platform/colors.dart';
import 'line_text.dart';

/// The look of the classes that the renderer of lines gives to its parts. The
/// numbers in `mtk1` and so on stand for the colors of [colorMap].
class TokenStyles(
  final EditorTheme _theme, {
  required final List<EditorColor>? _colorMap,
}) {
  /// The look of what has no class.
  PartStyle get defaultStyle =>
      PartStyle(color: _theme.getColor(kEditorForeground)?.toUi());

  /// Null for a class that is not one of the renderer.
  PartStyle? operator [](String className) => switch (className) {
    'mtki' => const PartStyle(isItalic: true),
    'mtkb' => const PartStyle(isBold: true),
    'mtku' => const PartStyle(isUnderlined: true),
    kCompositionClassName => PartStyle(
      isUnderlined: true,
      underlineColor: _theme.getColor(kEditorCompositionBorder)?.toUi(),
    ),
    kChosenCompositionClassName => PartStyle(
      isUnderlined: true,
      underlineColor: _theme.getColor(kEditorCompositionBorder)?.toUi(),
      isUnderlineThick: true,
    ),
    'mtks' => const PartStyle(isStruckThrough: true),
    'mtkw' || 'mtkz' => PartStyle(
      color: _theme.getColor(kEditorWhitespaces)?.toUi(),
      isImportant: true,
    ),
    'wwi' => PartStyle(
      color: _theme.getColor(kEditorWordWrapIndicator)?.toUi(),
    ),
    'mtkcontrol' => const PartStyle(
      color: Color(0xFFFFFFFF),
      background: Color(0xFF960000),
      isImportant: true,
    ),
    'mtkoverflow' => PartStyle(
      color: _theme.getColor(kButtonForeground)?.toUi(),
      background: _theme.getColor(kButtonBackground)?.toUi(),
      border:
          _theme.getColor(kContrastBorder)?.toUi() ??
          // As in a browser, which takes the color of the text for a border
          // without a color.
          _theme.getColor(kButtonForeground)?.toUi(),
    ),
    'inline-selected-text' => PartStyle(
      color: switch (_theme.getColor(kEditorSelectionForeground)) {
        final color? when !color.isTransparent => color.toUi(),
        _ => null,
      },
    ),
    _ when className.startsWith('mtk') => switch (int.tryParse(
      className.substring(3),
    )) {
      final index? => PartStyle(
        color: _colorMap?.elementAtOrNull(index)?.toUi(),
      ),
      null => null,
    },
    _ => null,
  };
}
