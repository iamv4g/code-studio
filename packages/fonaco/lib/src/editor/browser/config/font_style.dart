import 'dart:ui';

import 'package:donaco/donaco.dart' show BareFontInfo;

/// How Flutter draws a text in a font of the settings, which are written as in
/// CSS.
extension FontStyleOf on BareFontInfo {
  /// Without the height of a line, which is a matter of where it is drawn.
  TextStyle toTextStyle({
    Color? color,
    Color? background,
    bool isBold = false,
    bool isItalic = false,
    TextDecoration? decoration,
    Color? decorationColor,
    double? decorationThickness,
    bool hasLetterSpacing = true,
    bool hasTabularDigits = false,
  }) {
    final [family, ...fallback] = fontFamilies;
    return TextStyle(
      color: color,
      background: background == null ? null : (Paint()..color = background),
      fontFamily: family,
      fontFamilyFallback: fallback,
      fontSize: fontSize,
      fontWeight: isBold ? .bold : _weight,
      fontStyle: isItalic ? .italic : .normal,
      letterSpacing: hasLetterSpacing ? letterSpacing : 0,
      decoration: decoration,
      decorationColor: decorationColor,
      decorationThickness: decorationThickness,
      fontFeatures: [
        if (hasTabularDigits) const .tabularFigures(),
        ..._features,
      ],
      fontVariations: _variations,
    );
  }

  FontWeight get _weight => switch (fontWeight) {
    'normal' => .normal,
    'bold' => .bold,
    final weight => FontWeight(int.parse(weight)),
  };

  List<FontFeature> get _features => [
    for (final match in _readList(_feature, fontFeatureSettings))
      FontFeature(match[2]!, switch (match[3]?.toLowerCase()) {
        null || 'on' => 1,
        'off' => 0,
        final value => int.parse(value),
      }),
  ];

  List<FontVariation> get _variations => [
    for (final match in _readList(_variation, fontVariationSettings))
      FontVariation(match[2]!, double.parse(match[3]!)),
  ];
}

// A name has four characters, which Flutter requires too.
final _feature = RegExp(
  r'''\s*(["'])([\x20-\x7e]{4})\1(?:\s*(on|off|\+?\d{1,9}))?\s*(,|$)''',
  caseSensitive: false,
);
final _variation = RegExp(
  r'''\s*(["'])([\x20-\x7e]{4})\1\s*([+-]?(?:\d+(?:\.\d+)?|\.\d+)(?:e[+-]?\d+)?)\s*(,|$)''',
  caseSensitive: false,
);

/// The items of a list as in CSS, where one that is wrong makes all of it void.
List<Match> _readList(RegExp item, String settings) {
  final items = <Match>[];
  var start = 0;
  do {
    final match = item.matchAsPrefix(settings, start);
    if (match == null) {
      return const [];
    }
    items.add(match);
    start = match.end;
  } while (items.last[4] == ',');
  return items;
}
