import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:flutter/painting.dart' show TextPainter, TextSpan, TextStyle;

import '../../../../platform/colors.dart';
import '../../view/view_overlay.dart';
import '../../view/view_part.dart';
import 'decoration_style.dart';

typedef _IconKey = (DecorationIcon icon, Color? color);

/// A part of the view that paints decorations by their looks.
mixin DecorationPainter on ViewPart {
  /// The look of a class of decorations, or null if it paints nothing.
  DecorationStyle? Function(String className)? get styleOf;

  /// The icons that were painted the last time, so that a scroll lays out none.
  Map<_IconKey, TextPainter> _icons = {};
  Map<_IconKey, TextPainter> _iconsBefore = {};

  /// What the classes in [className] paint together, or null if that is nothing.
  DecorationStyle? findStyle(String className) => className
      .split(' ')
      .map((it) => styleOf?.call(it))
      .nonNulls
      .fold(null, (all, it) => all?.merge(it) ?? it);

  @override
  void dispose() {
    forgetIcons();
    super.dispose();
  }

  /// Lays them out again the next time, as another font may have come under the
  /// same name.
  void forgetIcons() {
    for (final painter in _icons.values) {
      painter.dispose();
    }
    _icons = {};
  }

  /// Runs [paint], in which all is painted that this part has. What it does not paint
  /// again is forgotten.
  void paintAll(void Function() paint) {
    _iconsBefore = _icons;
    _icons = {};
    try {
      paint();
    } finally {
      for (final painter in _iconsBefore.values) {
        painter.dispose();
      }
      _iconsBefore = {};
    }
  }

  /// Paints [style] in [box], with the icon in the middle. With [keepsBox] its lines
  /// lie inside.
  void paintStyle(
    Canvas canvas,
    DecorationStyle style,
    Rect box, {
    bool keepsBox = false,
  }) {
    final FontInfo(:pixelRatio) = context.configuration.options.get(.fontInfo);
    final snapped = snap(box);
    style.paint(canvas, snapped, pixelRatio: pixelRatio, keepsBox: keepsBox);
    if (style.icon case final icon?) {
      final key = (
        icon,
        icon.color ?? context.theme.getColor(kEditorForeground)?.toUi(),
      );
      final painter = _icons[key] ??= _iconsBefore.remove(key) ?? _layOut(key);
      final place = Rect.fromCenter(
        center: snapped.center,
        width: painter.width,
        height: painter.height,
      );
      painter.paint(canvas, snap(place).topLeft);
    }
  }

  static TextPainter _layOut(_IconKey key) {
    final (DecorationIcon(:icon, :size), color) = key;
    return TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          color: color,
          fontSize: size,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontFamilyFallback: icon.fontFamilyFallback,
        ),
      ),
      textDirection: .ltr,
    )..layout();
  }
}

/// An overlay that paints decorations by their looks.
mixin DecorationOverlay on ViewOverlay, DecorationPainter {
  @override
  void paint(Canvas canvas, Size size) =>
      paintAll(() => super.paint(canvas, size));
}
