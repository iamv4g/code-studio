import 'package:donaco/donaco.dart';

import '../scenario.dart';

/// Covers `color.ts`: conversions, changes, formats and what can be parsed.
class ColorScenario extends Scenario {
  const ColorScenario();

  @override
  String get name => 'color';

  static const _names = ['red', 'transparent', 'rebeccapurple', 'Red', ' red'];
  static const _numbers = ['0', '7', '-1', '+12', '128', '255', '256', '1.5'];

  static int _byte(Rng rng) =>
      const [0, 255, 300, -5][rng.below(8) % 4] + rng.below(2) * rng.below(256);

  static double _fraction(Rng rng) => switch (rng.below(6)) {
    0 => 0,
    1 => 1,
    2 => 1.5,
    _ => rng.below(100000) / 100000,
  };

  static String _css(Rng rng) => switch (rng.below(4)) {
    0 => _names[rng.below(_names.length)],
    1 => [
      '#',
      for (var i = const [3, 4, 6, 8, 5][rng.below(5)]; i > 0; i--)
        '0123456789abcdefABCDEFgG-'[rng.below(25)],
    ].join(),
    final kind =>
      '${kind == 2 ? 'rgb' : 'rgba'}(${[for (var i = kind + 1; i > 0; i--) _numbers[rng.below(_numbers.length)]].join(const [',', ', ', ',  ', ',', ', ', ' ,', ',\t'][rng.below(7)])})${const ['', '', ' x'][rng.below(3)]}',
  };

  @override
  Object? generate(Rng rng) => {
    'colors': [
      for (var i = 0; i < 3; i++)
        [
          rng.below(4),
          [_byte(rng), _byte(rng), _byte(rng)],
          [_fraction(rng), _fraction(rng), _fraction(rng), _fraction(rng)],
        ],
    ],
    // Null stands for what is not a number.
    'factor': switch (rng.below(8)) {
      0 => null,
      1 => -_fraction(rng),
      _ => _fraction(rng),
    },
    'css': _css(rng),
  };

  static double _double(Object? value) => (value! as num).toDouble();

  static EditorColor _create(Object? input) {
    final [kind, bytes, fractions] = input! as List<Object?>;
    final [r, g, b] = (bytes! as List<Object?>).cast<int>();
    final [s, l, v, a] = (fractions! as List<Object?>).map(_double).toList();
    return switch (kind) {
      0 || 1 => EditorColor(Rgba(r, g, b, a)),
      2 => .hsla(Hsla(r + g, s, l, a)),
      _ => .hsva(Hsva(r + g, s, v, a)),
    };
  }

  static Object? _describe(EditorColor? color) => color == null
      ? null
      : [
          [color.rgba.r, color.rgba.g, color.rgba.b, _json(color.rgba.a)],
          [
            color.hsla.h,
            ...[color.hsla.s, color.hsla.l, color.hsla.a].map(_json),
          ],
          [
            color.hsva.h,
            ...[color.hsva.s, color.hsva.v, color.hsva.a].map(_json),
          ],
        ];

  static List<Object?> _format(EditorColor color) => [
    color.toNumber32Bit(),
    '$color',
    color.formatRgb(),
    color.formatRgba(),
    color.formatHsl(),
    color.formatHsla(),
    color.formatHex(),
    color.formatHexA(),
    color.formatHexA(compact: true),
  ];

  /// JSON of JavaScript has null for what is not a number.
  static double? _json(double value) => value.isNaN ? null : value;

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final [a, b, c] = (input['colors']! as List<Object?>).map(_create).toList();
    final factor = (input['factor'] as num?)?.toDouble() ?? double.nan;
    final css = input['css']! as String;
    Object? parsed;
    try {
      parsed = _describe(EditorColor.parse(css));
    } on FormatException {
      parsed = 'invalid';
    }
    return [
      for (final color in [
        a,
        a.lighten(factor),
        a.darken(factor),
        a.fade(factor),
        a.opposite(),
        a.blend(b),
        a.mix(b, factor),
        a.mix(b),
        a.makeOpaque(b),
        a.flatten([b, c]),
        a.toLighterThan(b),
        a.toDarkerThan(b),
        a.toLighterThan(b, factor),
        a.toDarkerThan(b, factor),
        EditorColor.fromHex(css),
      ]) ...[_describe(color), _format(color)],
      parsed,
      a == b,
      a == EditorColor(a.rgba),
      a.relativeLuminance,
      a.isLighter,
      a.isLighterThan(b),
      a.isDarkerThan(b),
      a.isTransparent,
      a.isOpaque,
    ];
  }
}
