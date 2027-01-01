import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/colorized_bracket_pairs_decoration_provider.dart';

import '../scenario.dart';

/// A theme that sets some colors and leaves the others to their defaults.
class _Theme(Object? input) implements IColorTheme {
  final Map<String, Object?> _colors =
      (input! as Map<String, Object?>)['colors']! as Map<String, Object?>;

  @override
  final EditorColorScheme type = EditorColorScheme
      .values[(input! as Map<String, Object?>)['kind']! as int];

  @override
  EditorColor? getColor(ThemeColor color, {bool useDefault = true}) =>
      switch (_colors[color.id]) {
        final String hex => .fromHex(hex),
        _ => colorRegistry.resolveDefaultColor(color, this),
      };

  @override
  bool defines(ThemeColor color) => _colors.containsKey(color.id);
}

String _hex(Rng rng) => [
  '#',
  for (var i = const [3, 4, 6, 8][rng.below(4)]; i > 0; i--)
    '0123456789abcdefABCDEF'[rng.below(22)],
].join();

/// JSON of JavaScript has null for what is not a number.
double? _json(double value) => value.isNaN ? null : value;

Object? _describe(EditorColor? color) => color == null
    ? null
    : [
        [color.rgba.r, color.rgba.g, color.rgba.b, _json(color.rgba.a)],
        [
          color.hsla.h,
          ...[color.hsla.s, color.hsla.l, color.hsla.a].map(_json),
        ],
        '$color',
      ];

/// Covers `editorColorRegistry.ts` and the ported colors of
/// `platform/theme/common/colors`: every color in the four kinds of theme, also
/// when a theme sets a color to which others refer.
class ThemeColorsScenario extends Scenario {
  const ThemeColorsScenario();

  @override
  String get name => 'themeColors';

  static final List<String> _ids = [
    for (final color in colorRegistry.colors) color.id,
    // No color of the editor, but one of them refers to it.
    'sideBar.background',
    'unknown',
  ];

  /// The colors to which others refer.
  static final List<String> _referred = {
    for (final color in colorRegistry.colors)
      for (final kind in EditorColorScheme.values)
        ..._references(color.defaultFor(kind)),
  }.toList();

  static Iterable<String> _references(ColorValue? value) => switch (value) {
    null || HexColor() => const [],
    ColorIdentifier(:final id) => [id],
    DarkenedColor(:final value) ||
    LightenedColor(:final value) ||
    FadedColor(:final value) ||
    ColorWithOpacity(:final value) => _references(value),
    OpaqueColor(:final value, :final background) ||
    LessProminentColor(
      :final value,
      :final background,
    ) => [..._references(value), ..._references(background)],
    FirstColorOf(:final values) => values.expand(_references),
    ConditionalColor(:final condition, :final then, :final otherwise) => [
      condition.id,
      ..._references(then),
      ..._references(otherwise),
    ],
  };

  @override
  Object? generate(Rng rng) => {
    'theme': {
      'kind': rng.below(4),
      'colors': {
        for (var i = rng.below(6); i > 0; i--)
          _referred[rng.below(_referred.length)]: _hex(rng),
        if (rng.below(2) == 0) _ids[rng.below(_ids.length)]: _hex(rng),
      },
    },
    'ids': [for (var i = 0; i < 8; i++) _ids[rng.below(_ids.length)]],
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final theme = _Theme(input['theme']);
    final known = {for (final color in colorRegistry.colors) color.id};
    return [
      [
        for (final id in input['ids']! as List<Object?>)
          [
            known.contains(id),
            _describe(theme.getColor(ThemeColor(id! as String))),
          ],
      ],
      [
        if (imeInputBackground(theme) case final color?)
          '.monaco-editor .inputarea.ime-input { background-color: $color; }',
      ],
    ];
  }
}

/// Covers what the text model does with a theme: the colors of the brackets of
/// each level, of the text that was found, and those of the options of a decoration.
class ModelColorsScenario extends Scenario {
  const ModelColorsScenario();

  @override
  String get name => 'modelColors';

  static final List<String> _ofText = [
    for (final color in colorRegistry.colors)
      if (color.id.startsWith('editorBracketHighlight.') ||
          color.id.startsWith('editor.findMatch') &&
              color.id.endsWith('Foreground'))
        color.id,
  ];

  static Object? _color(Rng rng) => switch (rng.below(4)) {
    0 => null,
    1 => ['fixed', _hex(rng)],
    _ => [
      'theme',
      const ['editor.background', 'foreground', 'a'][rng.below(3)],
    ],
  };

  @override
  Object? generate(Rng rng) => {
    'theme': {
      'kind': rng.below(4),
      'colors': {
        for (final id in _ofText)
          // Without a color, or one that nobody sees
          if (rng.below(3) case final choice when choice > 0)
            id: choice == 1 ? '#ffffff00' : _hex(rng),
        if (rng.below(2) == 0) 'a': _hex(rng),
      },
    },
    'color': _color(rng),
    'darkColor': _color(rng),
  };

  static DecorationColor? _create(Object? color) => switch (color) {
    ['fixed', final String hex] => FixedDecorationColor(.fromHex(hex)),
    ['theme', final String id] => ThemeDecorationColor(ThemeColor(id)),
    _ => null,
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final theme = _Theme(input['theme']);
    final color = _create(input['color']);
    final darkColor = _create(input['darkColor']);
    return [
      [
        for (final (className, style)
            in themingRegistry.createStyles(theme).rules)
          [className, '${style.color}'],
      ],
      for (final options in [
        ModelDecorationOverviewRulerOptions(color: color, darkColor: darkColor),
        ModelDecorationMinimapOptions(
          color: color,
          darkColor: darkColor,
          position: .inline,
        ),
      ])
        options.getColor(theme)?.toString(),
    ];
  }
}

/// Covers the transforms of `colorUtils.ts`, one inside the other.
class ColorValuesScenario extends Scenario {
  const ColorValuesScenario();

  @override
  String get name => 'colorValues';

  static const _ids = ['a', 'b', 'c', 'editor.background', 'missing'];

  static double _factor(Rng rng) =>
      const [0.0, 1.0, 1.5, -0.5][rng.below(16) % 4] * (rng.below(2)) +
      rng.below(1000) / 1000;

  static List<Object?> _value(Rng rng, int depth) {
    List<Object?> nested() => _value(rng, depth - 1);
    return switch (rng.below(depth == 0 ? 4 : 14)) {
      0 => ['hex', _hex(rng)],
      1 || 2 || 3 => ['reference', _ids[rng.below(_ids.length)]],
      4 || 5 => ['darken', nested(), _factor(rng)],
      6 => ['lighten', nested(), _factor(rng)],
      7 => ['transparent', nested(), _factor(rng)],
      8 => ['withOpacity', nested(), _factor(rng)],
      9 => ['opaque', nested(), nested()],
      10 => ['oneOf', for (var i = rng.below(4); i > 0; i--) nested()],
      11 => [
        'ifDefinedThenElse',
        _ids[rng.below(_ids.length)],
        nested(),
        nested(),
      ],
      _ => ['lessProminent', nested(), nested(), _factor(rng), _factor(rng)],
    };
  }

  @override
  Object? generate(Rng rng) => {
    'theme': {
      'kind': rng.below(4),
      'colors': {
        for (final id in _ids.take(4))
          if (rng.below(4) > 0) id: _hex(rng),
      },
    },
    'value': _value(rng, 3),
  };

  static ColorValue _create(Object? input) {
    double number(Object? value) => (value! as num).toDouble();
    return switch (input! as List<Object?>) {
      ['hex', final String hex] => .hex(hex),
      ['reference', final String id] => ColorIdentifier(id),
      ['darken', final value, final factor] => .darken(
        _create(value),
        number(factor),
      ),
      ['lighten', final value, final factor] => .lighten(
        _create(value),
        number(factor),
      ),
      ['transparent', final value, final factor] => .transparent(
        _create(value),
        number(factor),
      ),
      ['withOpacity', final value, final opacity] => .withOpacity(
        _create(value),
        number(opacity),
      ),
      ['opaque', final value, final background] => .opaque(
        _create(value),
        _create(background),
      ),
      ['oneOf', ...final values] => .oneOf(values.map(_create).toList()),
      ['ifDefinedThenElse', final String id, final then, final otherwise] =>
        .ifDefinedThenElse(ThemeColor(id), _create(then), _create(otherwise)),
      [
        'lessProminent',
        final value,
        final background,
        final factor,
        final transparency,
      ] =>
        .lessProminent(
          _create(value),
          _create(background),
          factor: number(factor),
          transparency: number(transparency),
        ),
      final other => throw ArgumentError('No color value: $other'),
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    return _describe(_create(input['value']).resolve(_Theme(input['theme'])));
  }
}
