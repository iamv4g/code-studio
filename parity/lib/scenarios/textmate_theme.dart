import 'package:dextmate/src/encoded_token_attributes.dart';
import 'package:dextmate/src/grammar/scope.dart';
import 'package:dextmate/src/theme.dart';

import '../scenario.dart';

typedef _Json = Map<String, Object?>;

T _pick<T>(Rng rng, List<T> list) => list[rng.below(list.length)];

/// Compares how a theme makes scopes look, and the numbers for a token.
///
/// Left out is what makes upstream throw: a setting that is null, and a list of
/// scopes with one that is no text.
class TextmateThemeScenario extends Scenario {
  const TextmateThemeScenario();

  @override
  String get name => 'textmateTheme';

  @override
  Object? generate(Rng rng) => {
    'theme': {
      if (rng.below(50) > 0)
        'settings': rng.below(50) == 0
            ? 'none'
            : [for (var i = rng.below(12); i > 0; i--) _setting(rng)],
    },
    'colorMap': rng.below(8) == 0
        ? [
            null,
            for (final color in _colors) color.toUpperCase(),
          ].sublist(rng.below(2), _colors.length + 1 - rng.below(2))
        : null,
    'paths': [
      for (var i = 1 + rng.below(6); i > 0; i--)
        [for (var j = 1 + rng.below(5); j > 0; j--) _name(rng, 3)],
    ],
    'attributes': [
      for (var i = rng.below(4); i > 0; i--)
        [
          _pick(rng, const [0, 1, 7, 128, 255]),
          _pick(rng, const [null, 0, 1, 2, 3]),
          _pick(rng, const [null, true, false]),
          rng.below(17) - 1,
          _pick(rng, const [0, 1, 255, 256, 511]),
          _pick(rng, const [0, 1, 127, 128, 255]),
        ],
    ],
  };

  @override
  Object? run(Object? input) {
    final {
      'theme': raw as _Json,
      'colorMap': colorMap as List<Object?>?,
      'paths': paths as List<Object?>,
      'attributes': attributes as List<Object?>,
    } = input! as _Json;
    var value = const EncodedTokenAttributes(0);
    final numbers = [
      for (final change in attributes.cast<List<Object?>>())
        _describe(value = _changed(value, change)),
    ];
    final TokenTheme theme;
    try {
      theme = TokenTheme.parse(RawTheme(raw), colorMap: colorMap?.cast());
    } on ArgumentError {
      return ['missing color', numbers];
    }
    return [
      theme.colorMap,
      _describeStyle(theme.defaults),
      [
        for (final path in paths.cast<List<Object?>>())
          _describeStyle(theme.match(_scopeOf(path.cast()))),
      ],
      numbers,
    ];
  }

  static Scope _scopeOf(List<String> names) => names
      .skip(1)
      .fold(
        Scope.root(names.first, const []),
        (scope, name) => scope.push(name),
      );

  static Object _describeStyle(StyleAttributes style) => [
    style.fontStyle.value,
    style.foreground,
    style.background,
    style.fontFamily,
    style.fontSize,
    style.lineHeight,
  ];

  static EncodedTokenAttributes _changed(
    EncodedTokenAttributes attributes,
    List<Object?> change,
  ) {
    final [
      languageId as int,
      tokenType as int?,
      brackets as bool?,
      fontStyle as int,
      foreground as int,
      background as int,
    ] = change;
    return attributes.copyWith(
      languageId: languageId,
      tokenType: tokenType == null ? null : .values[tokenType],
      containsBalancedBrackets: brackets,
      fontStyle: FontStyle(fontStyle),
      foreground: foreground,
      background: background,
    );
  }

  static Object _describe(EncodedTokenAttributes attributes) => [
    attributes.value,
    attributes.languageId,
    attributes.tokenType.index,
    attributes.containsBalancedBrackets,
    attributes.fontStyle.value,
    attributes.foreground,
    attributes.background,
  ];
}

const _parts = ['a', 'b', 'a', 'cd'];

/// Now and then with a part that is empty.
String _name(Rng rng, int most) => [
  for (var i = 1 + rng.below(most); i > 0; i--)
    if (rng.below(40) == 0) '' else _pick(rng, _parts),
].join('.');

String _scope(Rng rng) {
  final result = StringBuffer(rng.below(20) == 0 ? ' ' : '');
  // Scopes of one part match often, so that there are rules to choose from.
  for (var i = _pick(rng, const [0, 0, 1, 1, 2, 3]); i > 0; i--) {
    if (rng.below(15) == 0) result.write('> ');
    result.write('${_name(rng, 2)} ');
    if (rng.below(4) == 0) result.write('> ');
  }
  if (rng.below(30) > 0) result.write(_name(rng, 3));
  return '$result';
}

Object? _scopes(Rng rng) => switch (rng.below(12)) {
  0 => null,
  1 => '',
  2 => 7,
  3 || 4 => [for (var i = rng.below(4); i > 0; i--) _scope(rng)],
  5 || 6 => [
    if (rng.below(4) == 0) ',',
    for (var i = 1 + rng.below(3); i > 0; i--) _scope(rng),
    if (rng.below(4) == 0) ',',
  ].join(_pick(rng, const [',', ', ', ',\n'])),
  _ => _scope(rng),
};

_Json _setting(Rng rng) {
  final scope = _scopes(rng);
  return {
    'scope': ?scope,
    if (rng.below(30) > 0)
      'settings': {
        if (rng.below(2) == 0) 'fontStyle': _pick(rng, _fontStyles),
        if (rng.below(2) == 0) 'foreground': _color(rng),
        if (rng.below(4) == 0) 'background': _color(rng),
        if (rng.below(6) == 0)
          'fontFamily': _pick(rng, const ['', 'F', 'G', 1]),
        if (rng.below(6) == 0) 'fontSize': _pick(rng, const [0, 1.5, 2, '2']),
        if (rng.below(6) == 0)
          'lineHeight': _pick(rng, const [0, 1.5, 3, true]),
      },
  };
}

const _fontStyles = [
  ...['', 'italic', 'bold', 'underline', 'strikethrough', 'normal'],
  ...['bold italic', 'italic  underline strikethrough', 'Bold', 3, null],
];

const _colors = ['#000000', '#ffffff', '#Ab12cd', '#abc', '#abcd', '#12345678'];

Object? _color(Rng rng) => rng.below(6) == 0
    ? _pick(rng, const ['', 'red', '#ab', '#abcde', '#1234567', ' #abc', 5])
    : _pick(rng, _colors);
