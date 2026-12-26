import 'dart:ui';

import 'package:donaco/donaco.dart' show BareFontInfo;

/// How Flutter draws a text in a font of the settings, which are written as in
/// CSS.
extension FontStyleOf on BareFontInfo {
  /// Without the height of a line, which is a matter of where it is drawn.
  TextStyle toTextStyle({
    Color? color,
    bool isBold = false,
    bool isItalic = false,
  }) {
    final [family, ...fallback] = fontFamilies;
    return TextStyle(
      color: color,
      fontFamily: family,
      fontFamilyFallback: fallback,
      fontSize: fontSize,
      fontWeight: isBold ? .bold : _weight,
      fontStyle: isItalic ? .italic : .normal,
      letterSpacing: letterSpacing,
      fontFeatures: _features,
      fontVariations: _variations,
    );
  }

  FontWeight get _weight => switch (fontWeight) {
    'normal' => .normal,
    'bold' => .bold,
    final weight => FontWeight(int.parse(weight)),
  };

  List<FontFeature> get _features => [
    for (final match in _feature.allMatches(fontFeatureSettings))
      FontFeature(match[2]!, switch (match[3]) {
        null || 'on' => 1,
        'off' => 0,
        final value => int.parse(value),
      }),
  ];

  List<FontVariation> get _variations => [
    for (final match in _variation.allMatches(fontVariationSettings))
      FontVariation(match[2]!, double.parse(match[3]!)),
  ];
}

// A name has four characters, which Flutter requires too.
final _feature = RegExp(
  r'''(["'])([\x20-\x7e]{4})\1(?:\s*(on|off|\d{1,9})\b)?''',
);
final _variation = RegExp(
  r'''(["'])([\x20-\x7e]{4})\1\s*([+-]?(?:\d+(?:\.\d+)?|\.\d+))''',
);
