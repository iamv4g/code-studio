/// The inputs with which the view is compared with that of VS Code.
library;

import 'scenario.dart';

const _words = [
  'const', 'value', 'x', 'i', '=>', '!=', '===', '->', 'fi', '{', '}', '();',
  // In the font of the tests, but not ASCII
  'Tiếng', 'Việt', 'ở', 'e\u0301', '←', '│', 'ß',
];

/// Widths of a character that Chrome does not round: it keeps places in 64ths of
/// a pixel. In the font of the tests a character is 0.6 times as wide as high.
const _fontSizes = [10, 15, 20, 25];

T _oneOf<T>(Rng rng, List<T> values) => values[rng.below(values.length)];

String _line(Rng rng) {
  final result = StringBuffer(
    _oneOf(rng, const ['', '', '  ', '\t', '\t\t', '    ']),
  );
  final count = switch (rng.below(12)) {
    0 => 0,
    1 => 60 + rng.below(200),
    _ => rng.below(12),
  };
  for (var i = 0; i < count; i++) {
    result
      ..write(_oneOf(rng, _words))
      ..write(_oneOf(rng, const [' ', ' ', ' ', '', '  ', '\t']));
  }
  return '$result';
}

Map<String, Object?> _options(Rng rng) => {
  if (rng.below(3) == 0)
    'wordWrap': _oneOf(rng, const ['off', 'on', 'wordWrapColumn', 'bounded']),
  if (rng.below(4) == 0) 'wordWrapColumn': 10 + rng.below(80),
  if (rng.below(4) == 0)
    'wrappingIndent': _oneOf(rng, const [
      'none',
      'same',
      'indent',
      'deepIndent',
    ]),
  if (rng.below(3) == 0)
    'renderWhitespace': _oneOf(rng, const [
      'none',
      'boundary',
      'selection',
      'trailing',
      'all',
    ]),
  if (rng.below(3) == 0) 'fontLigatures': rng.below(2) == 0,
  if (rng.below(3) == 0)
    'lineNumbers': _oneOf(rng, const ['on', 'off', 'relative', 'interval']),
  if (rng.below(4) == 0) 'glyphMargin': rng.below(2) == 0,
  if (rng.below(4) == 0) 'folding': rng.below(2) == 0,
  if (rng.below(4) == 0) 'scrollBeyondLastLine': rng.below(2) == 0,
  if (rng.below(4) == 0) 'scrollBeyondLastColumn': rng.below(12),
  if (rng.below(4) == 0)
    'padding': {'top': rng.below(30), 'bottom': rng.below(30)},
  if (rng.below(4) == 0)
    'minimap': {
      'enabled': rng.below(2) == 0,
      'side': _oneOf(rng, const ['left', 'right']),
    },
  if (rng.below(4) == 0) 'stopRenderingLineAfter': 20 + rng.below(60),
  if (rng.below(4) == 0) 'letterSpacing': rng.below(3),
  if (rng.below(4) == 0)
    'scrollbar': {
      'verticalScrollbarSize': 5 + rng.below(20),
      'horizontalScrollbarSize': 5 + rng.below(20),
      'horizontal': _oneOf(rng, const ['auto', 'visible', 'hidden']),
    },
  if (rng.below(4) == 0) 'cursorSurroundingLines': rng.below(6),
  if (rng.below(4) == 0) 'disableMonospaceOptimizations': rng.below(2) == 0,
};

/// Inputs that once differed and that chance finds too seldom. Each comparison has
/// them, behind the others.
const List<Map<String, Object?>> knownViewInputs = [
  // A line is wrapped between a letter and its accent.
  {
    'text': ' =>(); Tiếnge\u0301 │ ',
    'width': 504,
    'height': 417,
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 25,
      'lineHeight': 0,
      'wordWrap': 'wordWrapColumn',
      'wordWrapColumn': 13,
      'wrappingIndent': 'deepIndent',
    },
    'steps': <Object?>[],
    'places': [
      [1, 12],
      [1, 13],
      [1, 14],
      [1, 15],
      [1, 16],
      [1, 17],
    ],
  },
  // What is around the revealed line begins one pixel above the text.
  {
    'text': '\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n',
    'width': 400,
    'height': 82,
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 20,
    },
    'steps': [
      {'scrollTop': 5},
      {
        'reveal': [3, 1],
      },
    ],
    'places': <Object?>[],
  },
];

/// One editor with what happens to it, as JSON.
Map<String, Object?> createViewInput(Rng rng) {
  final lines = [
    for (var i = 0, n = _oneOf(rng, const [1, 5, 40, 120]); i < n; i++)
      _line(rng),
  ];
  List<int> place() => [1 + rng.below(lines.length), 1 + rng.below(80)];
  // Those that an edit names have to be there. None is between a letter and its
  // accent, where no cursor stands: an accent that comes to stand on another
  // character is as wide as the engine wants it.
  List<int> placeInText() {
    final line = rng.below(lines.length);
    final offset = rng.below(lines[line].length + 1);
    return [
      line + 1,
      1 + offset + (lines[line].startsWith('\u0301', offset) ? 1 : 0),
    ];
  }

  final options = {
    'fontFamily': 'JetBrains Mono',
    'fontSize': _oneOf(rng, _fontSizes),
    // 0 takes that of the font.
    'lineHeight': rng.below(2) == 0 ? 0 : 26 + rng.below(8),
    ..._options(rng),
  };
  final steps = <Map<String, Object?>>[];
  var isEdited = false;
  for (var i = 0; i < 5; i++) {
    steps.add(switch (rng.below(isEdited ? 4 : 6)) {
      0 => {'scrollTop': rng.below(lines.length * 24 + 50)},
      1 => {'scrollLeft': rng.below(1200)},
      2 => {'reveal': place()},
      3 => {'options': _options(rng)},
      final kind => () {
        // One edit, after which the lines are not known here any more.
        isEdited = true;
        final at = placeInText();
        if (kind == 4) {
          return {
            'insert': {
              'at': at,
              'text': _oneOf(rng, ['x', '\n', _line(rng), 'a\nb\nc']),
            },
          };
        }
        final to = placeInText();
        final isBefore = at[0] < to[0] || at[0] == to[0] && at[1] <= to[1];
        return {
          'remove': isBefore ? [...at, ...to] : [...to, ...at],
        };
      }(),
    });
  }
  final input = {
    'text': lines.join('\n'),
    'width': 200 + rng.below(700),
    'height': 100 + rng.below(500),
    'options': options,
    'steps': steps,
    'places': [for (var i = 0; i < 40; i++) place()],
  };
  return _canPartAccents(options, steps)
      ? _withWholeLetters(input) as Map<String, Object?>
      : input;
}

/// Whether a line can be wrapped between a letter and its accent while there is
/// space between letters. Then the accent stands on the indentation, and the two
/// engines do not make the space alike.
bool _canPartAccents(
  Map<String, Object?> options,
  List<Map<String, Object?>> steps,
) {
  final all = [
    options,
    for (final step in steps) ?step['options'] as Map<String, Object?>?,
  ];
  return all.any((it) => (it['letterSpacing'] ?? 0) != 0) &&
      all.any((it) => (it['wordWrap'] ?? 'off') != 'off');
}

/// [json] with one character for a letter and its accent.
Object? _withWholeLetters(Object? json) => switch (json) {
  final String text => text.replaceAll('e\u0301', 'é'),
  final List<Object?> list => [for (final it in list) _withWholeLetters(it)],
  final Map<String, Object?> map => {
    for (final MapEntry(:key, :value) in map.entries)
      key: _withWholeLetters(value),
  },
  _ => json,
};
