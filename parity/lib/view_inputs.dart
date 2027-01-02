/// The inputs with which the view is compared with that of VS Code.
library;

import 'dart:math' as math;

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

/// Without [hasCursorText] no cursor shows the character under it, which would be
/// seen in its color.
Map<String, Object?> _options(Rng rng, {required bool hasCursorText}) => {
  if (rng.below(2) == 0)
    'cursorStyle': _oneOf(rng, [
      ...['line', 'line-thin', 'block-outline', 'underline', 'underline-thin'],
      if (hasCursorText) ...['block', 'block'],
    ]),
  if (rng.below(3) == 0)
    'cursorWidth': _oneOf(rng, [
      0,
      1,
      2,
      if (hasCursorText) ...[3, 7, 100],
    ]),
  if (rng.below(3) == 0) 'cursorHeight': _oneOf(rng, const [0, 1, 9, 100]),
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
  if (rng.below(4) == 0)
    'experimentalWhitespaceRendering': _oneOf(rng, const [
      'svg',
      'font',
      'off',
    ]),
  if (rng.below(4) == 0) 'overviewRulerLanes': rng.below(4),
  if (rng.below(4) == 0) 'overviewRulerBorder': rng.below(2) == 0,
  if (rng.below(6) == 0) 'hideCursorInOverviewRuler': rng.below(2) == 0,
  if (rng.below(3) == 0) 'wordWrapIndicator': rng.below(4) > 0,
  if (rng.below(5) == 0)
    'rulers': [
      for (var i = rng.below(4); i > 0; i--)
        _oneOf(rng, [
          rng.below(90),
          {
            'column': rng.below(90),
            // One that is no color is left out, see port/notes/view.md.
            'color': _oneOf(rng, const ['#9030a0', '#c09010', null]),
          },
        ]),
    ],
  if (rng.below(3) == 0)
    'guides': {
      'bracketPairs': _oneOf(rng, const [true, true, false, 'active']),
      if (rng.below(2) == 0)
        'bracketPairsHorizontal': _oneOf(rng, const [true, false, 'active']),
      if (rng.below(3) == 0) 'highlightActiveBracketPair': rng.below(2) == 0,
      if (rng.below(3) == 0) 'indentation': rng.below(2) == 0,
      if (rng.below(3) == 0)
        'highlightActiveIndentation': _oneOf(rng, const [
          true,
          false,
          'always',
        ]),
    },
  if (rng.below(3) == 0) 'fontLigatures': rng.below(2) == 0,
  if (rng.below(3) == 0)
    'lineNumbers': _oneOf(rng, const ['on', 'off', 'relative', 'interval']),
  if (rng.below(3) == 0)
    'renderFinalNewline': _oneOf(rng, const ['on', 'off', 'dimmed']),
  if (rng.below(4) == 0) 'lineNumbersMinChars': 1 + rng.below(8),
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
  if (rng.below(6) == 0) 'columnSelection': rng.below(2) == 0,
  if (rng.below(4) == 0)
    'multiCursorModifier': _oneOf(rng, const ['alt', 'ctrlCmd']),
  if (rng.below(6) == 0) 'selectOnLineNumbers': rng.below(2) == 0,
  if (rng.below(4) == 0) 'roundedSelection': rng.below(2) == 0,
  if (rng.below(3) == 0)
    'renderLineHighlight': _oneOf(rng, const ['none', 'gutter', 'line', 'all']),
  if (rng.below(4) == 0) 'renderLineHighlightOnlyWhenFocus': rng.below(2) == 0,
  if (rng.below(4) == 0) 'disableMonospaceOptimizations': rng.below(2) == 0,
  if (rng.below(6) == 0)
    'mouseStyle': _oneOf(rng, const ['text', 'default', 'copy']),
};

/// The colors of the guides where an input has none. The page of VS Code has others
/// for them than VS Code itself.
const guideColors = {
  'editorIndentGuide.background1': '#205070',
  'editorIndentGuide.activeBackground1': '#207050',
};

/// The colors of what marks places in the text by itself: the brackets at a cursor, the
/// other places with the selected text and those with the symbol at the cursor. And those
/// of what folds lines. Nothing shines through them, and nothing else has them.
///
/// The lines around the marks of texts and symbols have none of their own: then there are lines only in
/// high contrast, from dots. Half of each number is a whole one, as the color of the
/// selected text is that without the focus.
const markColors = {
  'editorBracketMatch.background': '#604020',
  'editorBracketMatch.border': '#e0a060',
  'editor.selectionHighlightBackground': '#2060a0',
  'editor.wordHighlightBackground': '#60a020',
  'editor.wordHighlightStrongBackground': '#a02060',
  'editor.wordHighlightTextBackground': '#20a060',
  'editor.foldBackground': '#402080',
  'editor.foldPlaceholderForeground': '#806040',
  'editorGutter.foldingControlForeground': '#a08060',
  'editorOverviewRuler.bracketMatchForeground': '#e0a060',
  'editorOverviewRuler.selectionHighlightForeground': '#60a0e0',
  'editorOverviewRuler.wordHighlightForeground': '#a0e060',
  'editorOverviewRuler.wordHighlightStrongForeground': '#e060a0',
  'editorOverviewRuler.wordHighlightTextForeground': '#60e0a0',
};

/// Colors that nothing shines through, each far from the others.
///
/// With [hasCursorText] a character has the color of the cursor over it, so that
/// it is not seen.
Map<String, String> _colors(Rng rng, {required bool hasCursorText}) => {
  for (final (name, color) in const [
    ('editorCursor', '#ff00ff'),
    ('editorMultiCursor.primary', '#800000'),
    ('editorMultiCursor.secondary', '#008000'),
  ])
    if (hasCursorText || rng.below(2) == 0) ...{
      '$name.foreground': color,
      if (hasCursorText)
        '$name.background': color
      else if (rng.below(2) == 0)
        '$name.background': '#808000',
    },
  'editor.selectionBackground': '#0000ff',
  'editor.inactiveSelectionBackground': '#00ffff',
  if (rng.below(2) == 0) 'editor.lineHighlightBackground': '#ff0000',
  if (rng.below(2) == 0) 'editor.inactiveLineHighlightBackground': '#ffff00',
  if (rng.below(2) == 0) 'editor.lineHighlightBorder': '#00ff00',
  if (rng.below(2) == 0) 'editorGutter.background': '#404080',
  if (rng.below(4) == 0)
    'editorOverviewRuler.background': _oneOf(rng, const [
      '#405060',
      '#40506080',
    ]),
  if (rng.below(4) == 0) 'editorOverviewRuler.border': '#a0a0b0',
  'editorWhitespace.foreground': '#702050',
  'editorRuler.foreground': '#30a090',
  if (rng.below(2) == 0) ...{
    'editorIndentGuide.background2': '#507020',
    if (rng.below(3) > 0) 'editorIndentGuide.activeBackground2': '#502070',
  },
  if (rng.below(2) == 0) ...{
    'editorBracketPairGuide.background1': '#705020',
    'editorBracketPairGuide.activeBackground1': '#a05020',
  },
  'editorLineNumber.foreground': '#c06000',
  'editorLineNumber.activeForeground': '#00c060',
  'editorLineNumber.dimmedForeground': '#6000c0',
};

/// How the decorations of each class look, for both sides. Their colors appear
/// nowhere else, and none is the mixture of two others at a round corner.
///
/// Lines at the top or at the bottom of a box with `hasLinesOutside` would lie on
/// the line beside it, and in VS Code chance decides which one is in front.
const decorationLooks = <String, Map<String, Object?>>{
  'd-fill': {'background': '#a01b2c'},
  'd-frame': {
    'line': '#2c1ba0',
    'sides': ['left', 'top', 'right', 'bottom'],
    'lineWidth': 1,
  },
  'd-min': {'background': '#5c3a1b', 'minWidth': 20},
  'd-narrow': {'background': '#3a5c8c', 'width': 3},
  'd-outside': {
    'background': '#1b8ca0',
    'line': '#8c1ba0',
    'sides': ['left', 'right'],
    'lineWidth': 2,
    'hasLinesOutside': true,
  },
  'd-under': {
    'line': '#a08c1b',
    'sides': ['bottom'],
    'lineWidth': 3,
  },
  // This class alone has the ends of the lines.
  'findMatch': {'background': '#1ba02c'},
};

/// The look of the class of decorations for the number of a line.
const numberLook = {'color': '#c000c0', 'background': '#408040'};

/// Inputs that once differed and that chance finds too seldom, and one of a kind
/// that it does not make. Each comparison has them, behind the others.
final List<Map<String, Object?>> knownViewInputs = [
  // A press on a selection with a long line in view, while a cursor in folded lines waits
  // for a pause to be shown.
  {
    'text':
        '  x\n\tx\nx\n\t\t\n\tx\n\t\nx\n\t\tx\n    \n\t\t${'← a ' * 170}\n'
        '\t\t\n\t\tx\n\t\t\n  x\nx\n    \nx\n\tx\n\tx\n    x\nx\n    x\n'
        '\tx\n\t\n\tx\n  x\n${'← a ' * 170}\n'
        '  x\n  x\n\nx\n  x\n  x\n    x\nx\n\t\tx\n\tx\nx\n\t\tx\n${'← a ' * 170}',
    'width': 391,
    'height': 199,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 20,
      'lineHeight': 28,
      'minimap': {'enabled': false},
    },
    'steps': [
      {
        'remove': [14, 26, 27, 582],
      },
      {'fold': 'editor.foldAll'},
      {
        'mouse': [
          {'kind': 'down', 'after': 380, 'x': 120, 'y': 147, 'button': 0},
          {'kind': 'up', 'after': 20, 'x': 120, 'y': 147, 'button': 0},
          {'kind': 'down', 'after': 200, 'x': 157, 'y': 84, 'button': 0},
          {'kind': 'move', 'after': 0, 'x': 172, 'y': 199, 'button': 0},
          {'kind': 'frame', 'after': 8, 'x': 172, 'y': 199, 'button': 0},
          {'kind': 'move', 'after': 0, 'x': 282, 'y': 252, 'button': 0},
          {'kind': 'frame', 'after': 17, 'x': 282, 'y': 252, 'button': 0},
          {'kind': 'frame', 'after': 100, 'x': 282, 'y': 252, 'button': 0},
          {'kind': 'up', 'after': 20, 'x': 157, 'y': 84, 'button': 0},
          {'kind': 'down', 'after': 50, 'x': 157, 'y': 84, 'button': 0},
          {'kind': 'up', 'after': 20, 'x': 157, 'y': 84, 'button': 0},
          {
            'kind': 'drag',
            'after': 1000,
            'x': 52,
            'y': 147,
            'button': 0,
            'by': [
              [0, 40],
              [-14, 45],
              [-20, -55],
              [26, -39],
            ],
          },
        ],
      },
      {'fold': 'editor.unfold'},
      {
        'select': [
          [22, 68, 2, 12],
        ],
      },
      {
        'mouse': [
          {
            'kind': 'down',
            'after': 1000,
            'x': 71,
            'y': 40,
            'button': 0,
            'altKey': true,
          },
          {
            'kind': 'up',
            'after': 50,
            'x': 71,
            'y': 40,
            'button': 0,
            'altKey': true,
          },
        ],
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // A drag scrolls past a long line whose width is known later. What changes until then, as
  // the frame around a bracket did here, only `view_lines_test.dart` tries: the comparison
  // measures at once.
  {
    'text': [
      for (var line = 1; line <= 41; line++) line == 30 ? '← a ' * 170 : '{}',
    ].join('\n'),
    'width': 217,
    'height': 300,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 20,
      'lineHeight': 27,
      'minimap': {'enabled': false},
      'columnSelection': true,
      'guides': {
        'bracketPairs': true,
        'bracketPairsHorizontal': false,
        'indentation': false,
      },
    },
    'steps': [
      {'focus': true},
      {
        'mouse': [
          {'kind': 'down', 'after': 50, 'x': 156, 'y': 201, 'button': 0},
          {'kind': 'frame', 'after': 100, 'x': 137, 'y': 138, 'button': 0},
          {'kind': 'frame', 'after': 16, 'x': 137, 'y': 138, 'button': 0},
          {'kind': 'move', 'after': 0, 'x': 7, 'y': 386, 'button': 0},
          {'kind': 'frame', 'after': 100, 'x': 7, 'y': 386, 'button': 0},
          {'kind': 'frame', 'after': 100, 'x': 7, 'y': 386, 'button': 0},
          {'kind': 'up', 'after': 20, 'x': 156, 'y': 201, 'button': 0},
        ],
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // A cursor that has nothing to cut, and comes after a selection in the list but stands in
  // front of it. And a text of two characters that is typed in front of the same one,
  // and in its place.
  for (final (select, keys) in [
    (
      [
        [1, 4, 1, 6],
        [1, 2, 1, 2],
      ],
      [
        {'clipboard': 'cut'},
      ],
    ),
    (
      [
        [2, 1, 2, 1],
      ],
      [
        {'text': 'ab'},
        {'code': 'Home', 'modifiers': <String>[]},
        {'text': 'ab'},
      ],
    ),
    (
      [
        [3, 1, 3, 3],
      ],
      [
        {'text': 'ab'},
      ],
    ),
  ])
    {
      'text': 'abcdef\n\nab',
      'width': 300,
      'height': 80,
      'theme': 'vs',
      'colors': <String, String>{},
      'options': {
        'fontFamily': 'JetBrains Mono',
        'fontSize': 15,
        'lineHeight': 20,
        'minimap': {'enabled': false},
        'emptySelectionClipboard': false,
      },
      'steps': [
        {'focus': true},
        {'select': select},
        {'keys': keys},
      ],
      'places': <Object?>[],
      'points': <Object?>[],
    },
  // A place past the end is asked for, an option gets the value that it has by default, and the
  // text gets higher.
  {
    'text': 'abc',
    'width': 300,
    'height': 80,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 20,
      'minimap': {'enabled': false},
      'rulers': [
        {'column': 10, 'color': null},
      ],
      'scrollBeyondLastLine': true,
      'padding': {'top': 30},
    },
    'steps': [
      {'scrollTop': 300},
      {
        'options': {'foldingHighlight': true},
      },
      {
        'zones': [
          {'line': 1, 'pixels': 400, 'sendsClicks': false},
        ],
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // The text is narrower than its scrollbar, on which the mouse is not in the margin.
  {
    'text': 'abc',
    'width': 110,
    'height': 80,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 20,
      'minimap': {'enabled': false},
      'scrollbar': {'verticalScrollbarSize': 40},
    },
    'steps': <Object?>[],
    'places': <Object?>[],
    'points': [
      for (var x = 66; x < 110; x += 4) [x, 50],
    ],
  },
  // The margin gets more lanes and leaves less than no room for the text, in the last
  // two up to the edge of the editor with the widths that Linux and macOS have.
  for (final width in [202, 218, 226])
    {
      'text': 'a\nb\nc',
      'width': width,
      'height': 186,
      'theme': 'vs',
      'colors': <String, String>{},
      'options': {
        'fontFamily': 'JetBrains Mono',
        'fontSize': 25,
        'lineHeight': 0,
        'lineNumbersMinChars': 8,
      },
      'steps': [
        {
          'decorate': [
            {
              'range': [2, 1, 2, 2],
              'className': 'd-fill',
              'glyphMarginClassName': 'd-narrow',
              'blockClassName': 'd-under',
              'overviewRuler': {'color': '#c0b0a0', 'position': 7},
            },
            {
              'range': [2, 1, 2, 2],
              'className': 'd-fill',
              'glyphMarginClassName': 'd-outside',
              'glyphMarginLane': 3,
            },
          ],
        },
      ],
      'places': <Object?>[],
      'looks': decorationLooks,
      'numberLook': numberLook,
      'points': [
        [195, 60],
        [100, 30],
      ],
    },
  // The last line in view is injected text, which is wrapped behind the end of the
  // line, and has the active guide too.
  {
    'text': '    a\n    b\n    c',
    'width': 400,
    'height': 80,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 20,
      'wordWrap': 'wordWrapColumn',
      'wordWrapColumn': 10,
      'minimap': {'enabled': false},
    },
    'steps': [
      {
        'inject': [
          {
            'at': [2, 6],
            'text': ' word word word word',
          },
        ],
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // A line is wrapped between a letter and its accent.
  {
    'text': ' =>(); Tiếnge\u0301 │ ',
    'width': 504,
    'height': 417,
    'theme': 'vs',
    'colors': <String, String>{},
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
    'points': <Object?>[],
  },
  // What is around the revealed line begins one pixel above the text.
  {
    'text': '\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n',
    'width': 400,
    'height': 82,
    'theme': 'vs',
    'colors': <String, String>{},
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
    'points': <Object?>[],
  },
  // VS Code keeps a line above the view that it made before the text scrolled
  // in the same frame.
  {
    'text': '\t\t();\tßß\t←\t!= }\t-> const ←\t->=>\nViệt  fi \n    \n} ();{ \n\t\t} }  ',
    'width': 885,
    'height': 134,
    'theme': 'vs',
    'colors': {
      'editor.selectionBackground': '#0000ff',
      'editor.inactiveSelectionBackground': '#00ffff',
      'editor.lineHighlightBackground': '#ff0000',
      'editor.inactiveLineHighlightBackground': '#ffff00',
      'editor.lineHighlightBorder': '#00ff00',
    },
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 25,
      'lineHeight': 26,
      'wrappingIndent': 'none',
      'lineNumbers': 'on',
      'minimap': {'enabled': true, 'side': 'left'},
    },
    'steps': [
      {'scrollTop': 161},
      {
        'insert': {
          'at': [2, 10],
          'text': 'x',
        },
      },
      {'scrollTop': 126},
      {
        'options': {
          'renderWhitespace': 'selection',
          'fontLigatures': true,
          'lineNumbers': 'on',
          'scrollBeyondLastLine': false,
          'padding': {'top': 0, 'bottom': 26},
          'scrollbar': {
            'verticalScrollbarSize': 12,
            'horizontalScrollbarSize': 15,
            'horizontal': 'visible',
          },
        },
      },
      {
        'select': [
          [2, 6, 1, 42],
        ],
      },
      {'focus': true},
    ],
    'places': [
      [1, 38],
      [4, 41],
      [1, 56],
      [4, 33],
      [3, 47],
      [3, 56],
      [3, 53],
      [2, 16],
      [2, 5],
      [5, 57],
      [1, 32],
      [4, 54],
      [5, 24],
      [1, 3],
      [5, 5],
      [4, 30],
      [1, 36],
      [3, 51],
      [3, 66],
      [2, 27],
      [4, 73],
      [3, 49],
      [3, 28],
      [2, 17],
      [4, 65],
      [2, 36],
      [3, 37],
      [4, 71],
      [4, 56],
      [4, 33],
      [4, 30],
      [3, 45],
      [2, 63],
      [2, 6],
      [2, 79],
      [1, 54],
      [1, 68],
      [3, 44],
      [1, 77],
      [5, 38],
    ],
    'points': <Object?>[],
  },
  // The mouse is dragged below the editor and beside it.
  {
    'text': List.filled(40, 'one two three ' * 9).join('\n'),
    'width': 400,
    'height': 200,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 20,
      'lineHeight': 27,
      'minimap': {'enabled': false},
    },
    'steps': [
      {'scrollLeft': 500},
      for (final x in [450, -30])
        {
          'mouse': [
            for (final (kind, x, y, after) in [
              ('down', 200, 50, 1000),
              ('move', x, 230, 0),
              ('frame', x, 230, 16),
              ('frame', x, 230, 16),
              ('up', x, 230, 20),
            ])
              {'kind': kind, 'after': after, 'x': x, 'y': y, 'button': 0},
          ],
        },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // The mouse on the first pixel of the button behind a line that is too long, where
  // that is inside an injected text.
  {
    'text': 'one\n\ntwo',
    'width': 400,
    'height': 100,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 10,
      'lineHeight': 15,
      'stopRenderingLineAfter': 21,
      'minimap': {'enabled': false},
    },
    'steps': [
      {
        'inject': [
          for (var i = 0; i < 8; i++)
            {
              'at': [2, 1],
              'text': 'Việt',
            },
        ],
      },
    ],
    'places': <Object?>[],
    'points': [
      for (var x = 150; x < 200; x++) [x, 22],
    ],
  },
  // The mouse where a scrollbar was before it became narrower. Where the text also
  // scrolls sideways, VS Code draws the scrollbar again at once.
  {
    'text': List.filled(40, 'one two three ' * 9).join('\n'),
    'width': 400,
    'height': 200,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 20,
      'wordWrap': 'on',
      'minimap': {'enabled': false},
      'scrollbar': {'vertical': 'visible'},
    },
    'steps': [
      {
        'options': {
          'scrollbar': {
            'verticalScrollbarSize': 6,
            'horizontalScrollbarSize': 6,
            'vertical': 'visible',
          },
        },
      },
    ],
    'places': <Object?>[],
    'points': [
      for (var x = 376; x < 396; x++) [x, 90],
    ],
  },
  // The mouse where the lines around a sign cover a line decoration.
  {
    'text': 'one\ntwo\nthree',
    'width': 400,
    'height': 100,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 20,
      'lineNumbers': 'off',
      'minimap': {'enabled': false},
    },
    'looks': decorationLooks,
    'steps': [
      {
        'decorate': [
          for (final (line, name) in const [
            (1, 'd-outside'),
            (2, 'd-frame'),
            (3, null),
          ])
            {
              'range': [line, 1, line, 1],
              'className': 'none',
              'glyphMarginClassName': ?name,
              'linesDecorationsClassName': 'd-fill',
            },
        ],
      },
    ],
    'places': <Object?>[],
    'points': [
      for (var x = 14; x < 34; x++)
        for (final y in [10, 30, 50]) [x, y],
    ],
  },
  // Signs in three lanes beside a zone, the mouse on each lane, and an edit after
  // which another line needs them.
  {
    'text': 'one\ntwo\nthree\nfour',
    'width': 400,
    'height': 200,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 20,
      'minimap': {'enabled': false},
    },
    'looks': decorationLooks,
    'steps': [
      {
        'decorate': [
          for (final (line, lane, name) in const [
            (2, 1, 'd-fill'),
            (2, 2, 'd-frame'),
            (2, 3, 'd-under'),
            (3, 3, 'd-fill'),
            (4, 1, 'findMatch'),
          ])
            {
              'range': [line, 1, line, 1],
              'className': 'none',
              'glyphMarginClassName': name,
              'glyphMarginLane': lane,
            },
        ],
      },
      {
        'zones': [
          for (final line in [1, 2])
            {'line': line, 'pixels': 30, 'sendsClicks': true},
        ],
      },
      {
        'mouse': [
          for (final x in [10, 30, 50])
            for (final y in [40, 60, 80])
              for (final (kind, after) in const [('down', 1000), ('up', 20)])
                {'kind': kind, 'after': after, 'x': x, 'y': y, 'button': 0},
        ],
      },
      {'zones': <Object?>[]},
      {
        'insert': {
          'at': [1, 2],
          'text': '\n',
        },
      },
      {
        'remove': [1, 1, 3, 1],
      },
    ],
    'places': <Object?>[],
    'points': [
      for (var x = 0; x < 75; x += 3)
        for (final y in [10, 40, 60, 80]) [x, y],
    ],
  },
  // The mouse in the middle of a tab beside an injected text, where on Linux the
  // width of a character decides, which is not exact.
  {
    'text': '\tone\ntwo',
    'width': 400,
    'height': 100,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 20,
      'lineHeight': 27,
      'minimap': {'enabled': false},
    },
    'steps': [
      {
        'inject': [
          {
            'at': [1, 2],
            'text': ' → value ',
          },
        ],
      },
    ],
    'places': <Object?>[],
    'points': [
      for (var x = 60; x < 200; x++) [x, 13],
    ],
  },
  // The same for both ends of a drag, which are beside injected texts.
  {
    'text': 'one two',
    'width': 400,
    'height': 100,
    'theme': 'vs',
    'colors': {
      'editor.selectionBackground': '#0000ff',
      'editor.inactiveSelectionBackground': '#00ffff',
    },
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 10,
      'lineHeight': 15,
      'minimap': {'enabled': false},
    },
    'steps': [
      {
        'inject': [
          for (var column = 1; column < 8; column++)
            {
              'at': [1, column],
              'text': 'x',
            },
        ],
      },
      for (var x = 60; x < 84; x++)
        {
          'mouse': [
            for (final (kind, x, after) in [
              ('down', x, 1000),
              ('move', x + 30, 0),
              ('up', x + 30, 20),
            ])
              {'kind': kind, 'after': after, 'x': x, 'y': 7, 'button': 0},
          ],
        },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // Signs that are divided only because there are so many of them. It compares
  // where the pieces are, not what is painted in them.
  {
    'text': '=' * 10000,
    'width': 600,
    'height': 100,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 0,
    },
    'steps': <Object?>[
      {'scrollLeft': 9000 - 200},
      {'scrollLeft': 45000 - 200},
      {
        'reveal': [1, 10001],
      },
    ],
    'places': [
      [1, 1000],
      [1, 1001],
      [1, 5001],
      [1, 9999],
      [1, 10001],
    ],
    'points': [
      [100, 10],
      [301, 10],
      [420, 10],
    ],
  },
  // Letters whose width is added up. On Linux the engine makes each a little
  // narrower than its font.
  {
    'text': '${'Tiếng Việt, đường ưỡn ' * 454}\nab',
    'width': 600,
    'height': 100,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 20,
      'lineHeight': 0,
    },
    'steps': <Object?>[
      {'scrollLeft': 60000 - 200},
      {
        'reveal': [1, 9989],
      },
    ],
    'places': [
      [1, 1000],
      [1, 5001],
      [1, 9989],
    ],
    'points': [
      [100, 10],
      [301, 10],
    ],
  },
  // A file of ASCII with added texts that are not. The accents are characters of
  // their own, but take no cell.
  {
    'text': 'final x = 1;\nab',
    'width': 600,
    'height': 100,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 0,
    },
    'steps': <Object?>[
      {
        'inject': [
          {
            'at': [1, 8],
            'text': 'e\u0301e\u0301',
          },
          {
            'at': [2, 2],
            'text': 'Vie\u0323\u0302t',
          },
        ],
      },
    ],
    'places': [
      [1, 7],
      [1, 8],
      [1, 13],
      [2, 3],
    ],
    'points': [
      for (final y in const [10, 30])
        for (var x = 62; x < 220; x += 9) [x, y],
    ],
  },
  for (final lineHeight in const [19, 26, 34])
    for (final hasFocus in const [true, false])
      _createEdgeInput(lineHeight, hasFocus: hasFocus),
  // One and several lines, and a text that is higher than the view
  for (final lineCount in const [1, 3, 30])
    for (final hasPadding in const [true, false])
      _createZoneEdgeInput(lineCount, hasPadding: hasPadding),
  // A text is composed at several cursors, first with the cursor in front of it.
  // Another cursor has a selection, which it has to replace too.
  {
    'text': 'ViệtTiếng =>  fi │ value  ',
    'width': 400,
    'height': 80,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 20,
    },
    'steps': [
      {'focus': true},
      {
        'select': [
          [1, 9, 1, 9],
          [1, 12, 1, 21],
          [1, 10, 1, 25],
        ],
      },
      {
        'keys': [
          {
            'compose': 'd',
            'selected': [0, 0],
          },
          {
            'compose': 'd',
            'selected': [0, 1],
          },
          {
            'compose': 'đ',
            'selected': [0, 1],
          },
          {
            'compose': 'đ',
            'selected': [0, 1],
          },
          {
            'compose': 'đo',
            'selected': [2, 2],
          },
          {
            'compose': 'đơ',
            'selected': [0, 0],
          },
          {
            'compose': 'đời',
            'selected': [1, 1],
          },
        ],
      },
      {
        'keys': [
          {'commit': 'đời'},
        ],
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // The selected letter is composed over itself, so that nothing is left of the step.
  // VS Code finds the way back of the second one only by the rule of the comparison.
  for (final composed in const [
    ['´', 'é'],
    ['´'],
  ])
    {
      'text': 'abé d',
      'width': 400,
      'height': 80,
      'theme': 'vs',
      'colors': <String, String>{},
      'options': {
        'fontFamily': 'JetBrains Mono',
        'fontSize': 15,
        'lineHeight': 20,
      },
      'steps': [
        {'focus': true},
        {
          'select': [
            [1, 3, 1, 4],
          ],
        },
        {
          'keys': [
            for (final text in composed)
              {
                'compose': text,
                'selected': [1, 1],
              },
          ],
        },
        {
          'keys': [
            {'commit': 'é'},
          ],
        },
        for (final modifiers in const [
          ['ctrlCmd'],
          ['ctrlCmd', 'shift'],
          ['ctrlCmd'],
        ])
          {
            'keys': [
              {'code': 'KeyZ', 'modifiers': modifiers},
            ],
          },
      ],
      'places': <Object?>[],
      'points': <Object?>[],
    },
  // The same with the selection in another line, and the cursor in front until the end.
  {
    'text': 'one\ntwo',
    'width': 400,
    'height': 80,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 20,
    },
    'steps': [
      {'focus': true},
      {
        'select': [
          [2, 1, 2, 1],
          [1, 2, 1, 4],
        ],
      },
      {
        'keys': [
          {
            'compose': '´',
            'selected': [0, 0],
          },
          {
            'compose': 'é',
            'selected': [0, 0],
          },
        ],
      },
      {
        'keys': [
          {'commit': 'é'},
        ],
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // The press gives the focus, which shows a cursor under the mouse. The place is
  // the one beside which the mouse was before.
  {
    'text': 'ab',
    'width': 400,
    'height': 100,
    'theme': 'vs',
    // The letter in the cursor is not compared.
    'colors': {
      'editorCursor.foreground': '#ff00ff',
      'editorCursor.background': '#ff00ff',
    },
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 0,
      'lineNumbers': 'off',
      'glyphMargin': false,
      'folding': false,
      'cursorStyle': 'block',
      'cursorBlinking': 'solid',
    },
    'steps': [
      {
        'mouse': [
          for (final kind in const ['down', 'up'])
            {'kind': kind, 'after': 20, 'x': 17, 'y': 8, 'button': 0},
        ],
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // Two clicks at one place in two steps, which are no double click.
  {
    'text': 'abc def',
    'width': 400,
    'height': 100,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 0,
    },
    'steps': [
      for (var i = 0; i < 2; i++)
        {
          'mouse': [
            for (final kind in const ['down', 'up'])
              {'kind': kind, 'after': 20, 'x': 120, 'y': 8, 'button': 0},
          ],
        },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // The text can be scrolled further, and nothing else changes. When all lines are
  // in view, their widths are added up for each picture anyway.
  {
    'text': 'a line that is longer than the view is wide${'\n' * 9}',
    'width': 300,
    'height': 100,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 10,
      'lineHeight': 15,
      'minimap': {'enabled': false},
    },
    'steps': [
      {
        'options': {'scrollBeyondLastColumn': 9},
      },
      {
        'options': {'scrollBeyondLastColumn': 0},
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // The indentation of a wrapped line is longer than what is shown of a line.
  {
    'text': '\t\t\t\t\tone two three four five six',
    'width': 400,
    'height': 100,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 10,
      'lineHeight': 15,
      'stopRenderingLineAfter': 20,
      'wordWrap': 'wordWrapColumn',
      'wordWrapColumn': 40,
      'wrappingIndent': 'deepIndent',
      'minimap': {'enabled': false},
    },
    'steps': <Object?>[],
    'places': [
      [1, 30],
      [1, 36],
    ],
    // The second one is on the button behind the second row.
    'points': [
      [100, 20],
      [250, 20],
    ],
  },
  // A composed text is committed as it is while the cursor is in front of it. Redo
  // has the cursor behind it.
  {
    'text': 'ab',
    'width': 400,
    'height': 80,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 20,
    },
    'steps': [
      {'focus': true},
      {
        'select': [
          [1, 2, 1, 2],
        ],
      },
      {
        'keys': [
          {
            'compose': 'x',
            'selected': [1, 1],
          },
          {
            'compose': 'xin',
            'selected': [0, 0],
          },
        ],
      },
      {
        'keys': [
          {'commit': 'xin'},
        ],
      },
      {
        'keys': [
          {
            'code': 'KeyZ',
            'modifiers': ['ctrlCmd'],
          },
        ],
      },
      {
        'keys': [
          {
            'code': 'KeyZ',
            'modifiers': ['ctrlCmd', 'shift'],
          },
        ],
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // A listener scrolls the second editor when that tells of its new size, before it
  // looks whether it has to keep the lines that it had in view. The editor in which the
  // user types tells of its size only after that.
  {
    'text': '\n' * 60,
    'width': 300,
    'height': 100,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 10,
      'lineHeight': 15,
    },
    'other': {
      'width': 300,
      'height': 100,
      'options': {
        'fontFamily': 'JetBrains Mono',
        'fontSize': 10,
        'lineHeight': 15,
      },
    },
    'steps': [
      {
        'other': {'scrollTop': 300},
      },
      {
        'type': {'into': 'first', 'text': '\n'},
        'reply': {'from': 'other', 'on': 'size', 'scroll': 'other', 'top': 600},
      },
      // Without a listener it keeps them.
      {
        'type': {'into': 'first', 'text': '\n'},
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // Two selections meet in the middle of the row at the lower edge of the view, below
  // which the second one goes on. Its corner there is round in VS Code only.
  {
    'text': 'abcdefghi\njk',
    'width': 300,
    'height': 20,
    'theme': 'vs',
    'colors': {'editor.selectionBackground': '#0000ff'},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 20,
    },
    'steps': [
      {'focus': true},
      {
        'select': [
          [1, 1, 1, 6],
          [1, 6, 2, 2],
        ],
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // A drag below the editor draws a long line only to find the text at the mouse, and
  // scrolls on before anyone sees it. It has to end with `up`, as a page in which the
  // button is still held goes on scrolling until it is read.
  {
    'text': [
      'x\n' * 14,
      '=== Việt fi  -> i  é xi value ở  !=  ß é  éconst!=  != { Việt fi=== ở │ fi ở=>  fi {i  } Việtconst => ',
      '{ ();  const  ===} {ở  Việt ß -> =>i i } (); Việt  x -> ();  Tiếng ß Việt ß Tiếng ();->  fi === fi é { T',
      '\nxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx' * 5,
    ].join(),
    'width': 444,
    'height': 121,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 32,
      'cursorBlinking': 'solid',
    },
    'steps': [
      {
        'zones': [
          {'line': 3, 'lines': 2, 'sendsClicks': false},
        ],
      },
      {
        'reveal': [5, 38],
      },
      {'zones': <Object?>[]},
      {
        'mouse': [
          {'kind': 'down', 'after': 50, 'x': 356, 'y': 91, 'button': 1},
          {'kind': 'move', 'after': 0, 'x': 183, 'y': 174, 'button': 1},
          {'kind': 'frame', 'after': 17, 'x': 183, 'y': 174, 'button': 1},
          {'kind': 'frame', 'after': 8, 'x': 183, 'y': 174, 'button': 1},
          {'kind': 'frame', 'after': 100, 'x': 198, 'y': 113, 'button': 1},
          {'kind': 'up', 'after': 20, 'x': 198, 'y': 113, 'button': 1},
        ],
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // Spaces and tabs with signs, all and then only the selected ones, where the first
  // cursor stands right of the second one
  {
    'text': 'a b\tc d\ne  ',
    'width': 400,
    'height': 100,
    'theme': 'vs',
    'colors': {
      'editorWhitespace.foreground': '#702050',
      'editor.selectionBackground': '#0000ff',
      'editor.inactiveSelectionBackground': '#00ffff',
    },
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 20,
      'lineHeight': 24,
      'renderWhitespace': 'all',
      'minimap': {'enabled': false},
    },
    'steps': [
      {
        'options': {'renderWhitespace': 'selection'},
      },
      {
        'select': [
          [1, 4, 1, 8],
          [1, 1, 1, 4],
          [2, 1, 2, 4],
        ],
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // The mouse beside injected texts whose spaces have their signs in the text
  {
    'text': 'x yz\nx yz\nx yz',
    'width': 300,
    'height': 100,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 20,
      'lineHeight': 24,
      'renderWhitespace': 'all',
      'experimentalWhitespaceRendering': 'off',
      'minimap': {'enabled': false},
    },
    'steps': [
      {
        'inject': [
          {
            'at': [1, 4],
            'text': ' a b ',
          },
          {
            'at': [2, 2],
            'text': 'ab',
          },
          {
            'at': [3, 3],
            'text': 'ab',
          },
        ],
      },
    ],
    'places': <Object?>[],
    'points': [
      for (final y in [12, 36, 60])
        for (var x = 60; x < 200; x += 3) [x, y],
    ],
  },
  // The mouse on both halves of a space that begins an injected text behind another one
  {
    'text': 'xyz',
    'width': 300,
    'height': 100,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 20,
      'lineHeight': 24,
      'renderWhitespace': 'all',
      'experimentalWhitespaceRendering': 'off',
      'minimap': {'enabled': false},
    },
    'steps': [
      {
        'inject': [
          {
            'at': [1, 2],
            'text': 'ab',
          },
          {
            'at': [1, 2],
            'text': ' cd',
          },
        ],
      },
    ],
    'places': <Object?>[],
    'points': [
      for (var x = 60; x < 200; x += 2) [x, 12],
    ],
  },
  // Widgets in the margin beside a line that begins with rows of injected text. One of
  // several lines stands beside the first row with text of the line itself.
  {
    'text': 'one\ntwo\nthree\nfour',
    'width': 300,
    'height': 240,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 20,
      'lineHeight': 24,
      'wordWrap': 'wordWrapColumn',
      'wordWrapColumn': 8,
      'minimap': {'enabled': false},
    },
    'steps': [
      {
        'inject': [
          {
            'at': [2, 1],
            'text': 'aaaaaaa bbbbbbb ',
          },
        ],
      },
      for (final (line, lineCount) in const [(2, 3), (2, 1), (1, 2)]) ...[
        {'scrollTop': 0},
        {
          'widgets': {
            'content': <Object?>[],
            'overlay': <Object?>[],
            'margin': [
              {'line': line, 'lineCount': lineCount, 'lane': 1, 'zIndex': 0},
            ],
          },
        },
        {'scrollTop': 60},
      ],
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // A line so long that the error, which the engine on Linux adds to each character of
  // this size, comes to more than a pixel in twenty
  {
    'text': 'x' * 1568,
    'width': 611,
    'height': 294,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 30,
      'scrollBeyondLastColumn': 0,
    },
    'steps': [
      {'scrollLeft': 100000},
    ],
    'places': [
      [1, 1569],
    ],
    'points': <Object?>[],
  },
  // Two cursors whose surrounding begins one pixel above the text: both scroll to what
  // is typed. The last line has a letter, as the number of an empty one is dimmed on
  // Linux.
  {
    'text': '\n\n\n\n\n\nx',
    'width': 300,
    'height': 300,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 20,
      'padding': {'top': 19, 'bottom': 0},
    },
    'steps': [
      {'focus': true},
      {
        'select': [
          [5, 1, 5, 1],
          [6, 1, 6, 1],
        ],
      },
      {
        'keys': [
          {'text': 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx'},
        ],
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // A sign that a space has only because it is part of the text, at the end of an
  // injected text.
  {
    'text': '\tab',
    'width': 600,
    'height': 80,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 20,
      'renderWhitespace': 'boundary',
      'experimentalWhitespaceRendering': 'off',
    },
    'steps': [
      {
        'inject': [
          {
            'at': [1, 1],
            'text': ' x ',
          },
        ],
      },
    ],
    'points': [
      [60, 10],
      [62, 10],
      [64, 10],
      [66, 10],
      [68, 10],
      [70, 10],
      [72, 10],
      [74, 10],
      [76, 10],
      [78, 10],
      [80, 10],
      [82, 10],
      [84, 10],
      [86, 10],
      [88, 10],
      [90, 10],
      [92, 10],
      [94, 10],
      [96, 10],
      [98, 10],
      [100, 10],
      [102, 10],
      [104, 10],
      [106, 10],
      [108, 10],
      [110, 10],
      [112, 10],
      [114, 10],
      [116, 10],
      [118, 10],
      [120, 10],
      [122, 10],
      [124, 10],
      [126, 10],
      [128, 10],
    ],
    'places': <Object?>[],
  },
  // Where one block cursor ends, the next one begins.
  {
    'text': 'abcdefgh',
    'width': 300,
    'height': 100,
    'theme': 'vs',
    'colors': {
      for (final part in const ['foreground', 'background'])
        for (final kind in const ['primary', 'secondary'])
          'editorMultiCursor.$kind.$part': '#008000',
    },
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'letterSpacing': 1,
      'lineHeight': 20,
      'lineNumbers': 'off',
      'cursorStyle': 'block',
    },
    'steps': [
      {
        'select': [
          for (var column = 2; column < 6; column++) [1, column, 1, column],
        ],
      },
      {'focus': true},
    ],
    'points': [
      for (var x = 20; x < 80; x++) [x, 10],
    ],
    'places': <Object?>[],
  },
  // A drag past the lower edge brings widgets into view that lie over their lines. In
  // the second one they also lie over a widget that was in view.
  for (final hasOld in const [false, true])
    {
      'text': List.filled(30, 'x' * 60).join('\n'),
      'width': 400,
      'height': 100,
      'theme': 'vs',
      'colors': <String, String>{},
      'options': {
        'fontFamily': 'JetBrains Mono',
        'fontSize': 15,
        'lineHeight': 20,
      },
      'steps': [
        {
          'widgets': {
            'content': [
              if (hasOld)
                {
                  'at': [5, 1],
                  'preference': [0],
                  'width': 1000,
                  'height': 90,
                  'focusesText': false,
                },
              for (var line = 7; line < 12; line++)
                {
                  'at': [line, 1],
                  'preference': [0],
                  'width': 1000,
                  'height': 20,
                  'focusesText': false,
                },
            ],
            'overlay': <Object?>[],
            'margin': <Object?>[],
          },
        },
        {
          'mouse': [
            for (final (kind, after, y) in const [
              ('down', 50, 50),
              ('move', 0, 120),
              ('frame', 100, 120),
              ('up', 20, 50),
            ])
              {'kind': kind, 'after': after, 'x': 170, 'y': y, 'button': 0},
          ],
        },
      ],
      'points': <Object?>[],
      'places': <Object?>[],
    },
  // A drag below the editor passes a line that nobody sees. It counts where the port knows
  // its width without another layout: for a short line, a line of one piece, and in a
  // monospace font for ASCII, also with signs for its spaces, and for Vietnamese letters.
  for (final (line, isMonospace, whitespace) in [
    ('x' * 60, true, 'all'),
    ('ế' * 60, true, 'all'),
    ('ế' * 60, false, 'all'),
    ('const ' * 50, true, 'all'),
    ('const ' * 50, false, 'all'),
    ('tiếng ' * 50, true, 'all'),
    ('tiếng ' * 50, true, 'none'),
    ('tiếng ' * 50, false, 'all'),
    ('tiếng │ ' * 40, true, 'all'),
    ('│' * 300, true, 'all'),
  ])
    {
      'text': [for (var i = 1; i <= 60; i++) i == 7 ? line : 'x' * 5]
          .join('\n'),
      'width': 244,
      'height': 100,
      'theme': 'vs',
      'colors': <String, String>{},
      'options': {
        'fontFamily': 'JetBrains Mono',
        'fontSize': 20,
        'lineHeight': 20,
        'lineNumbers': 'off',
        'minimap': {'enabled': false},
        'renderWhitespace': whitespace,
        'experimentalWhitespaceRendering': 'off',
        'disableMonospaceOptimizations': !isMonospace,
      },
      'steps': [
        {
          'mouse': [
            for (final (kind, after, x, y) in const [
              ('down', 1000, 100, 30),
              ('move', 0, 78, 150),
              ('frame', 100, 78, 150),
              ('frame', 100, 78, 150),
              ('frame', 17, 78, 150),
              ('up', 20, 78, 150),
            ])
              {'kind': kind, 'after': after, 'x': x, 'y': y, 'button': 1},
          ],
        },
      ],
      'places': <Object?>[],
      'points': <Object?>[],
    },
  // Cursors behind the ruler and beside it. The mouse there is on the ruler.
  {
    'text': 'x' * 40,
    'width': 213,
    'height': 100,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 10,
      'lineHeight': 20,
      'lineNumbers': 'off',
      'minimap': {'enabled': false},
    },
    'steps': [
      {'focus': true},
      {
        'select': [
          for (var column = 20; column < 40; column += 2)
            [1, column, 1, column],
        ],
      },
    ],
    'points': [
      for (var x = 180; x < 213; x++) [x, 10],
    ],
    'places': <Object?>[],
  },
  // A widget over another one and below that over the text. It begins at a whole pixel
  // and then within one, where the mouse is in the middle between two columns.
  for (final (column, other) in const [
    (12, null),
    (20, [1, 2]),
  ])
    {
      'text': List.filled(10, 'x' * 40).join('\n'),
      'width': 400,
      'height': 200,
      'theme': 'vs',
      'colors': <String, String>{},
      'options': {
        'fontFamily': 'JetBrains Mono',
        'fontSize': 15,
        'lineHeight': 20,
        'lineNumbers': 'off',
      },
      'steps': [
        {
          'widgets': {
            'content': [
              {
                'at': [1, 1],
                'preference': [2],
                'width': 300,
                'height': 50,
                'focusesText': false,
              },
              {
                'at': [1, column],
                'other': ?other,
                'preference': [2],
                'width': 101,
                'height': 150,
                'focusesText': false,
              },
            ],
            'overlay': <Object?>[],
            'margin': <Object?>[],
          },
        },
      ],
      'points': [
        for (final y in const [45, 130])
          for (var x = 120; x < 260; x++) [x, y],
      ],
      'places': <Object?>[],
    },
  // A widget that may leave the editor, in one that is narrower than its margin, with the
  // text scrolled to the side. The mouse is where the widget must not be.
  {
    'text': 'x' * 40,
    'width': 140,
    'height': 200,
    'theme': 'vs-dark',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 20,
      'lineHeight': 0,
      'lineNumbersMinChars': 8,
      'minimap': {'enabled': false},
    },
    'steps': [
      {
        'widgets': {
          'content': [
            {
              'at': [1, 12],
              'preference': [2],
              'width': 60,
              'height': 40,
              'overflows': true,
              'focusesText': false,
            },
          ],
          'overlay': <Object?>[],
          'margin': <Object?>[],
        },
      },
      {'scrollLeft': 200},
    ],
    'points': [
      [72, 45],
    ],
    'places': <Object?>[],
  },
  // A press and a finger at both sides of a widget whose edges are on macOS 3/64 behind a
  // whole pixel, 5/64 before one, and 35/64 behind one. The first two show it when the
  // widget is found a tenth of a pixel beside its place. With a spacing in whole thousandths
  // the port has the widths of Chrome on Linux too, see `withoutScaleError`. A press beside
  // the widget first moves the cursor away.
  for (final (letterSpacing, left) in const [
    (0.75, 146),
    (0.625, 143),
    (0.25, 136),
  ])
    {
      'text': List.filled(10, 'x' * 40).join('\n'),
      'width': 400,
      'height': 200,
      'theme': 'vs',
      'colors': <String, String>{},
      'options': {
        'fontFamily': 'JetBrains Mono',
        'fontSize': 15,
        'letterSpacing': letterSpacing,
        'lineHeight': 20,
        'lineNumbers': 'off',
      },
      'steps': [
        {
          'widgets': {
            'content': [
              {
                'at': [1, 20],
                'other': [1, 2],
                'preference': [2],
                'width': 101,
                'height': 50,
                'focusesText': false,
              },
            ],
            'overlay': <Object?>[],
            'margin': <Object?>[],
          },
        },
        {
          'mouse': [
            for (final edge in [left, left + 101])
              for (var x = edge - 1; x <= edge + 2; x++) ...[
                {'kind': 'hold', 'after': 1000, 'x': x, 'y': 45, 'button': 0},
                for (final (x, y) in [(60, 110), (x, 45)])
                  for (final (kind, after) in const [
                    ('down', 1000),
                    ('up', 20),
                  ])
                    {'kind': kind, 'after': after, 'x': x, 'y': y, 'button': 0},
              ],
          ],
        },
      ],
      'points': [
        for (final edge in [left, left + 101])
          for (var x = edge - 1; x <= edge + 2; x++) [x, 45],
      ],
      'places': <Object?>[],
    },
  // Exactly at the end of the button behind a line that is too long, also in the first row
  // of pixels below it, which still belongs to the last line.
  {
    'text': 'x' * 40,
    'width': 400,
    'height': 80,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 10,
      'lineHeight': 30,
      'lineNumbers': 'off',
      'stopRenderingLineAfter': 10,
    },
    'steps': <Object?>[],
    'points': [
      for (final y in const [29, 30])
        for (var x = 230; x <= 260; x++) [x, y],
    ],
    'places': <Object?>[],
  },
  // The row of pixels below a zone behind the last line. Below this text the browser finds
  // nothing.
  {
    'text': 'ab ',
    'width': 200,
    'height': 80,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 10,
      'lineHeight': 15,
      'lineNumbers': 'off',
      'renderWhitespace': 'trailing',
      'experimentalWhitespaceRendering': 'off',
      'disableMonospaceOptimizations': true,
    },
    'steps': [
      {
        'zones': [
          {'line': 1, 'pixels': 8, 'sendsClicks': false},
        ],
      },
    ],
    'points': [
      for (var y = 22; y <= 24; y++)
        for (final x in const [44, 50, 56, 120]) [x, y],
    ],
    'places': <Object?>[],
  },
  // Two selections meet in the line that comes to the top. The one that ends there was
  // below a longer line before.
  {
    'text': 'xxxxxxxxxx\nab\nxxxxxxxxxx\n\n\n\n\n',
    'width': 200,
    'height': 60,
    'theme': 'vs',
    'colors': {'editor.selectionBackground': '#0000ff'},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 10,
      'lineHeight': 15,
      'lineNumbers': 'off',
    },
    'steps': [
      {'focus': true},
      {
        'select': [
          [2, 3, 3, 8],
          [1, 1, 2, 3],
        ],
      },
      {'scrollTop': 15},
    ],
    'points': <Object?>[],
    'places': <Object?>[],
  },
  // Two narrow selections meet in the last line in view, and one of them goes on below.
  {
    'text': 'xxxxxxxxxx\nab\nxxxxxxxxxx\n\n\n',
    'width': 200,
    'height': 30,
    'theme': 'vs',
    'colors': {'editor.selectionBackground': '#0000ff'},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 10,
      'lineHeight': 15,
      'lineNumbers': 'off',
    },
    'steps': [
      {'focus': true},
      {
        'select': [
          [2, 2, 2, 3],
          [2, 3, 3, 8],
        ],
      },
    ],
    'points': <Object?>[],
    'places': <Object?>[],
  },
  // A selection that begins and ends between a letter and its accent.
  for (final theme in const ['hc-black', 'hc-light'])
    {
      'text': 'ae\u0301b\nae\u0301b',
      'width': 200,
      'height': 60,
      'theme': theme,
      'colors': {'editor.selectionBackground': '#0000ff'},
      'options': {
        'fontFamily': 'JetBrains Mono',
        'fontSize': 10,
        'lineHeight': 15,
        'lineNumbers': 'off',
      },
      'steps': [
        {'focus': true},
        {
          'select': [
            [1, 3, 2, 3],
          ],
        },
      ],
      'points': [
        for (final y in const [7, 22])
          for (var x = 40; x <= 60; x += 2) [x, y],
      ],
      'places': <Object?>[],
    },
  // The scrollbar of the other editor goes and comes back with lower lines, as the
  // only long line is just above the view. Then the first editor changes the text in
  // two edits. The letter has to come first: with the new line alone, both sides jump
  // to the scroll position from before, whether they know the line at the top or not.
  {
    'text': [
      for (var line = 1; line <= 40; line++) line == 36 ? 'x' * 80 : 'ab',
    ].join('\n'),
    'width': 400,
    'height': 114,
    'theme': 'vs',
    'colors': <String, Object?>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 25,
      'lineHeight': 32,
      'lineNumbers': 'on',
    },
    'other': {
      'width': 635,
      'height': 114,
      'options': {
        'fontFamily': 'JetBrains Mono',
        'fontSize': 25,
        'lineHeight': 32,
        'wordWrap': 'off',
        'scrollBeyondLastLine': false,
      },
    },
    'steps': [
      {
        'other': {'scrollTop': 1100},
      },
      {
        'other': {'scrollTop': 1178},
      },
      {
        'other': {
          'options': {'lineHeight': 27},
        },
      },
      {
        'type': {'into': 'first', 'text': 'z\n'},
      },
    ],
    'points': <Object?>[],
    'places': <Object?>[],
  },
  // A drag goes up to the end of a wrapped row, where another selection ends.
  {
    'text': 'abcdefghijklmnop\nabcdefgh',
    'width': 300,
    'height': 100,
    'theme': 'vs',
    'colors': {'editor.selectionBackground': '#0000ff'},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 10,
      'lineHeight': 20,
      'lineNumbers': 'off',
      'wordWrap': 'wordWrapColumn',
      'wordWrapColumn': 8,
    },
    'steps': [
      {'focus': true},
      {
        'select': [
          [1, 5, 1, 9],
        ],
      },
      {
        'mouse': [
          for (final (kind, after, x, y) in const [
            ('down', 1000, 60, 50),
            ('move', 0, 200, 10),
            ('up', 20, 200, 10),
          ])
            {
              'kind': kind,
              'after': after,
              'x': x,
              'y': y,
              'button': 0,
              'altKey': true,
            },
        ],
      },
    ],
    'points': <Object?>[],
    'places': <Object?>[],
  },
  // A drag below the editor comes to the last row, the longest, and the text scrolls back
  // before anyone sees it. All rows are injected texts, so that nothing gets selected.
  {
    'text': '',
    'width': 300,
    'height': 100,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 10,
      'lineHeight': 33,
      'lineNumbers': 'off',
      'wordWrap': 'wordWrapColumn',
      'wordWrapColumn': 80,
    },
    'steps': [
      {
        'inject': [
          for (final length in const [60, 60, 60, 60, 70])
            {
              'at': [1, 1],
              'text': '${'x' * length} ',
            },
        ],
      },
      {
        'mouse': [
          for (final (kind, after, y) in const [
            ('down', 1000, 6),
            ('move', 0, 101),
            ('frame', 100, 101),
            ('up', 20, 6),
          ])
            {'kind': kind, 'after': after, 'x': 100, 'y': y, 'button': 1},
        ],
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // A finger taps where a block will stand as soon as the text has the focus.
  {
    'text': 'abc',
    'width': 400,
    'height': 80,
    'theme': 'vs',
    'colors': {
      'editorCursor.foreground': '#ff00ff',
      'editorCursor.background': '#ff00ff',
      'editorMultiCursor.primary.foreground': '#800000',
      'editorMultiCursor.primary.background': '#800000',
      'editorMultiCursor.secondary.foreground': '#008000',
      'editorMultiCursor.secondary.background': '#008000',
    },
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 20,
      'cursorStyle': 'block',
    },
    'steps': [
      {
        'mouse': [
          {'kind': 'tap', 'after': 1000, 'x': 97, 'y': 10, 'button': 0},
        ],
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // The mouse is on the button behind a line that is too long, but in the line above.
  {
    'text': '\n\t← e\n \n\tx \n\n\t\n  =x \n \n  f);fi value\t-> i i  i│ ();\n    │ fi Việt Việ{\t} ← con    éở',
    'width': 350,
    'height': 518,
    'theme': 'vs-dark',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 25,
      'lineHeight': 26,
      'cursorBlinking': 'solid',
      'stopRenderingLineAfter': 27,
    },
    'steps': [
      {'scrollLeft': 361},
      {'scrollTop': 226},
    ],
    'points': [
      [197, 5],
    ],
    'places': <Object?>[],
  },
  // A finger scrolls until only shorter lines are left and rests before it leaves, then
  // the text gets less room.
  {
    'text': 'abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz\nb\nb',
    'width': 300,
    'height': 150,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 50,
      'glyphMargin': false,
      'folding': false,
    },
    'steps': [
      {'scrollLeft': 500},
      {
        'insert': {
          'at': [1, 30],
          'text': '\n',
        },
      },
      {
        'mouse': [
          {
            'kind': 'drag',
            'after': 1000,
            'x': 120,
            'y': 50,
            'button': 0,
            'by': [
              [0, -31],
            ],
          },
        ],
      },
      {
        'options': {'glyphMargin': true},
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // Columns are selected down to the edge, where the mouse is on the right half of a space
  // that ends an injected text and whose sign is part of the text.
  {
    'text': 'ab\n' * 20 + 'ab',
    'width': 500,
    'height': 124,
    'theme': 'vs-dark',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 31,
      'folding': false,
      'renderWhitespace': 'all',
      'experimentalWhitespaceRendering': 'off',
    },
    'steps': [
      {
        'inject': [
          for (var line = 6; line <= 21; line++)
            {
              'at': [line, 2],
              'text': 'cd ',
            },
        ],
      },
      {
        'mouse': [
          for (final (kind, after, y) in const [
            ('down', 1000, 10),
            ('move', 0, 150),
            ('frame', 100, 150),
            ('up', 20, 10),
          ])
            {'kind': kind, 'after': after, 'x': 119, 'y': y, 'button': 1},
        ],
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // The mouse is on such spaces in, in front of and behind injected texts.
  {
    'text': 'a  b\t\nab',
    'width': 500,
    'height': 124,
    'theme': 'vs-dark',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 31,
      'folding': false,
      'renderWhitespace': 'all',
      'experimentalWhitespaceRendering': 'off',
    },
    'steps': [
      {
        'inject': [
          for (final (column, text) in const [
            (2, ' c  d '),
            (3, ' ef '),
            (6, '  '),
          ])
            {
              'at': [1, column],
              'text': text,
            },
        ],
      },
    ],
    'places': <Object?>[],
    'points': [
      for (var x = 86; x < 270; x++) [x, 10],
    ],
  },
  // The middle of the last line in view is under the scrollbar, and the button of the line
  // above, which has come into view by scrolling up, reaches into its first rows of pixels.
  {
    'text': List.filled(9, 'abcdefghij klm nop' * 4).join('\n'),
    'width': 531,
    'height': 105,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 25,
      'lineHeight': 27,
      'stopRenderingLineAfter': 28,
    },
    'steps': [
      {'scrollTop': 83},
      {'scrollLeft': 493},
      {'scrollTop': 0},
    ],
    'places': <Object?>[],
    'points': [
      for (final x in const [133, 300])
        for (var y = 75; y < 93; y++) [x, y],
    ],
  },
  // Two selections that touch at an injected text. When the lines are wrapped at another
  // place, inside that text, both have its first part, whose spaces have one sign each.
  {
    'text': '\n!=  x\t\u2190\n\n\nx',
    'width': 381,
    'height': 236,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 0,
      'wordWrap': 'bounded',
      'wordWrapIndicator': true,
    },
    'steps': [
      {
        'inject': [
          for (final column in const [7, 6])
            {
              'at': [2, column],
              'text': ' \u2192 value ',
            },
        ],
      },
      {
        'mouse': [
          {'kind': 'down', 'after': 380, 'x': 92, 'y': 129, 'button': 1},
          {'kind': 'move', 'after': 0, 'x': 326, 'y': -77, 'button': 1},
          {'kind': 'frame', 'after': 100, 'x': 326, 'y': -77, 'button': 1},
          {'kind': 'up', 'after': 20, 'x': 326, 'y': -77, 'button': 1},
        ],
      },
      {
        'options': {'wordWrapColumn': 23},
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
  // A drag of columns below the editor, with the mouse left of the text and beside the
  // decoration of a wrapped line
  {
    'text': List.filled(9, '    ${'abc ' * 20}').join('\n'),
    'width': 400,
    'height': 205,
    'theme': 'vs',
    'colors': <String, String>{},
    'options': {
      'fontFamily': 'JetBrains Mono',
      'fontSize': 15,
      'lineHeight': 20,
      'wordWrap': 'on',
      'minimap': {'enabled': false},
    },
    'looks': {
      'd-narrow': {'background': '#3a5c8c', 'width': 3},
    },
    'steps': [
      {
        'decorate': [
          {
            'range': [1, 1, 9, 1],
            'className': 'd-fill',
            'linesDecorationsClassName': 'd-narrow',
          },
        ],
      },
      {
        'mouse': [
          {'kind': 'down', 'after': 50, 'x': 200, 'y': 50, 'button': 1},
          {'kind': 'move', 'after': 0, 'x': 90, 'y': 210, 'button': 1},
          {'kind': 'frame', 'after': 16, 'x': 90, 'y': 210, 'button': 1},
          {'kind': 'up', 'after': 20, 'x': 90, 'y': 210, 'button': 1},
        ],
      },
    ],
    'places': <Object?>[],
    'points': <Object?>[],
  },
];

/// Zones in front of the first line and behind the last one, and the mouse at each
/// of their edges, when the text is scrolled to its start and to its end.
Map<String, Object?> _createZoneEdgeInput(
  int lineCount, {
  required bool hasPadding,
}) => {
  'text': List.filled(lineCount, 'one two').join('\n'),
  'width': 400,
  'height': 200,
  'theme': 'vs',
  'colors': <String, String>{},
  'options': {
    'fontFamily': 'JetBrains Mono',
    'fontSize': 15,
    'lineHeight': 20,
    'scrollBeyondLastLine': false,
    'minimap': {'enabled': false},
    if (hasPadding) 'padding': {'top': 10, 'bottom': 10},
  },
  'steps': [
    for (final sendsClicks in const [true, false]) ...[
      {
        'zones': [
          for (final line in [0, lineCount])
            for (final pixels in const [1, 30])
              {'line': line, 'pixels': pixels, 'sendsClicks': sendsClicks},
        ],
      },
      for (final top in const [0, 10000]) ...[
        {'scrollTop': top},
        {
          'mouse': [
            for (final y in const [12, 30, 150, 170])
              for (final (kind, after) in const [('down', 1000), ('up', 20)])
                {'kind': kind, 'after': after, 'x': 100, 'y': y, 'button': 0},
          ],
        },
      ],
    ],
  ],
  'places': <Object?>[],
  'points': [
    for (final x in const [10, 100, 300])
      for (var y = 5; y < 185; y++) [x, y],
  ],
};

/// The mouse in the rows of pixels where one line ends and the next begins, and
/// where the last one ends, beside cursors in the first and in the last line. A
/// random place is seldom there.
Map<String, Object?> _createEdgeInput(
  int lineHeight, {
  required bool hasFocus,
}) => {
  'text': 'fi Việt\n\tone\nab',
  'width': 500,
  'height': 200,
  'theme': 'vs',
  'colors': {
    for (final kind in const ['', '.primary', '.secondary'])
      for (final part in const ['foreground', 'background'])
        '${kind.isEmpty ? 'editorCursor' : 'editorMultiCursor'}$kind.$part':
            '#ff00ff',
  },
  'options': {
    'fontFamily': 'JetBrains Mono',
    'fontSize': 15,
    'lineHeight': lineHeight,
    'cursorWidth': 2,
  },
  'steps': [
    {'focus': hasFocus},
    {
      'select': [
        [1, 1, 1, 1],
        [3, 1, 3, 1],
        [3, 3, 3, 3],
      ],
    },
    {
      'select': [
        [2, 1, 2, 1],
        [3, 2, 3, 2],
      ],
    },
    {
      'options': {'cursorStyle': 'block'},
    },
  ],
  'places': <Object?>[],
  'points': [
    for (final line in const [1, 2, 3])
      for (final y in const [-1, 0, 1])
        for (var x = 60; x < 130; x += 3) [x, line * lineHeight + y],
  ],
};

/// One editor with what happens to it, as JSON.
Map<String, Object?> createViewInput(Rng rng) {
  var lines = [
    for (var i = 0, n = _oneOf(rng, const [1, 5, 40, 120]); i < n; i++)
      _line(rng),
    // Whose number is shown as `renderFinalNewline` wants it
    if (rng.below(3) == 0) '',
  ];
  final text = lines.join('\n');
  List<int> place() => [1 + rng.below(lines.length), 1 + rng.below(80)];
  // Those that an edit names have to be there. None is between a letter and its
  // accent, where no cursor stands: an accent that comes to stand on another
  // character is as wide as the engine wants it.
  int pastAccent(int line, int column) {
    final text = lines.elementAtOrNull(line - 1) ?? '';
    return column <= text.length && text.startsWith('\u0301', column - 1)
        ? column + 1
        : column;
  }

  List<int> placeInText() {
    final line = rng.below(lines.length);
    return [
      line + 1,
      pastAccent(line + 1, 1 + rng.below(lines[line].length + 1)),
    ];
  }

  final hasCursorText = rng.below(2) == 0;
  final options = {
    'fontFamily': 'JetBrains Mono',
    'fontSize': _oneOf(rng, _fontSizes),
    // 0 takes that of the font.
    'lineHeight': rng.below(2) == 0 ? 0 : 26 + rng.below(8),
    // Blinking is a matter of time.
    'cursorBlinking': 'solid',
    ..._options(rng, hasCursorText: hasCursorText),
  };
  final width = 200 + rng.below(700);
  final height = 100 + rng.below(500);
  final steps = <Map<String, Object?>>[
    if (rng.below(3) > 0) {'focus': true},
  ];
  var isEdited = false;

  /// Puts [text] between two places of [lines].
  void replace(List<int> from, List<int> to, String text) {
    final [startLine, startColumn] = from;
    final [endLine, endColumn] = to;
    final start = lines[startLine - 1].substring(0, startColumn - 1);
    final end = lines[endLine - 1].substring(endColumn - 1);
    lines = [
      ...lines.take(startLine - 1),
      ...'$start$text$end'.split('\n'),
      ...lines.skip(endLine),
    ];
  }

  List<int> selection() {
    // Half of them near the top, where most of a view is.
    final [line, column] = rng.below(2) == 0
        ? place()
        : [1 + rng.below(math.min(lines.length, 12)), 1 + rng.below(30)];
    if (rng.below(3) == 0) {
      final cursor = [line, pastAccent(line, column)];
      return [...cursor, ...cursor];
    }
    final [startLine, startColumn, endLine, endColumn] = switch (rng.below(3)) {
      // Mostly of a few lines, so that both ends are in view
      0 => [...place(), line, column],
      _ => [
        line,
        column,
        math.min(line + rng.below(4), lines.length),
        1 + rng.below(40),
      ],
    };
    return [
      startLine,
      pastAccent(startLine, startColumn),
      endLine,
      pastAccent(endLine, endColumn),
    ];
  }

  Map<String, Object?> decoration() {
    final [startLine, startColumn, endLine, endColumn] = selection();
    final isInOrder =
        startLine < endLine || startLine == endLine && startColumn <= endColumn;
    final range = isInOrder
        ? [startLine, startColumn, endLine, endColumn]
        : [endLine, endColumn, startLine, startColumn];
    if (range[0] < range[2] && rng.below(4) == 0) {
      // One that is shown when it is empty ends with the line before then.
      range[3] = 1;
    }
    final classes = decorationLooks.keys.toList();
    return {
      'range': range,
      'className': switch (rng.below(8)) {
        // Half of them of the same class, so that some touch each other
        0 || 1 || 2 => 'd-frame',
        3 => 'd-fill',
        // In the order of the table: in CSS the later rule counts, and in the port
        // the later class.
        4 =>
          (classes..removeAt(rng.below(classes.length)))
              .skip(rng.below(classes.length - 1))
              .take(2)
              .join(' '),
        _ => _oneOf(rng, classes),
      },
      if (rng.below(6) == 0) 'isWholeLine': true,
      if (rng.below(3) == 0) 'showIfCollapsed': true,
      if (rng.below(3) == 0) 'shouldFillLineOnLineBreak': true,
      if (rng.below(4) == 0) 'zIndex': rng.below(3),
      // Of so many lines, so that the text above others can move by whole ones
      if (rng.below(6) == 0) 'lineHeight': 2 + rng.below(2),
      if (rng.below(4) == 0) 'lineNumberClassName': 'n-mark',
      for (final name in const [
        'marginClassName',
        'linesDecorationsClassName',
        'firstLineDecorationClassName',
      ])
        if (rng.below(4) == 0) name: _oneOf(rng, classes),
      if (rng.below(6) == 0) ...{
        'blockClassName': _oneOf(rng, classes),
        if (rng.below(3) == 0) 'blockIsAfterEnd': true,
        if (rng.below(3) == 0) 'blockDoesNotCollapse': true,
        if (rng.below(3) == 0)
          'blockPadding': [for (var i = 0; i < 4; i++) rng.below(9)],
      },
      if (rng.below(2) == 0)
        'overviewRuler': {
          'color': _oneOf(rng, const [
            '#a0b0c0',
            '#c0b0a0',
            'rgba(176, 192, 160, 0.5)',
          ]),
          // The lanes from the left, and all of them
          'position': _oneOf(rng, const [1, 2, 4, 7]),
        },
      if (rng.below(3) == 0) ...{
        'glyphMarginClassName': _oneOf(rng, classes),
        // The lanes from the left, the middle one without a word
        if (rng.below(4) > 0) 'glyphMarginLane': 1 + rng.below(3),
      },
    };
  }

  Map<String, Object?> decorate() => {
    'decorate': [
      for (var n = _oneOf(rng, const [0, 1, 4, 4, 12, 12]); n > 0; n--)
        decoration(),
    ],
  };

  if (rng.below(2) == 0) {
    steps.add(decorate());
  }
  for (var i = 0; i < 6; i++) {
    steps.add(switch (rng.below(isEdited ? 11 : 13)) {
      0 => {'scrollTop': rng.below(lines.length * 24 + 50)},
      1 => {'scrollLeft': rng.below(1200)},
      2 => {'reveal': place()},
      3 => {'options': _options(rng, hasCursorText: hasCursorText)},
      4 || 5 => {
        'select': [
          for (var n = _oneOf(rng, const [1, 1, 2, 5]); n > 0; n--) selection(),
        ],
      },
      6 => {'focus': rng.below(3) > 0},
      7 => decorate(),
      8 => {
        // Many, so that the mouse finds some of them
        'inject': [
          for (var i = 0; i < 40; i++)
            {
              'at': placeInText(),
              'text': _oneOf(rng, const [': int', 'x', ' → value ', 'Việt']),
            },
        ],
      },
      9 || 10 => {'mouse': _createMouseSteps(rng, width, height)},
      final kind => () {
        isEdited = true;
        final at = placeInText();
        if (kind == 11) {
          final inserted = _oneOf(rng, ['x', '\n', _line(rng), 'a\nb\nc']);
          replace(at, at, inserted);
          return {
            'insert': {'at': at, 'text': inserted},
          };
        }
        final to = placeInText();
        final isBefore = at[0] < to[0] || at[0] == to[0] && at[1] <= to[1];
        final (start, end) = isBefore ? (at, to) : (to, at);
        replace(start, end, '');
        return {
          'remove': [...start, ...end],
        };
      }(),
    });
  }
  if (rng.below(3) == 0) {
    // A line above the view gets higher, so that the text moves by whole lines
    // and nothing else changes. Not if it is too short to scroll that far.
    final same = decorate();
    steps.addAll([
      same,
      {'scrollTop': 100 + rng.below(300)},
      {
        'decorate': [
          ...same['decorate']! as List<Object?>,
          {
            'range': [1, 1, 1, 1],
            'className': 'd-fill',
            'lineHeight': 2 + rng.below(2),
          },
        ],
      },
    ]);
  }
  final input = {
    'text': text,
    'width': width,
    'height': height,
    'theme': _oneOf(rng, const ['vs', 'vs-dark', 'hc-black', 'hc-light']),
    'colors': _colors(rng, hasCursorText: hasCursorText),
    'options': options,
    'looks': decorationLooks,
    'numberLook': numberLook,
    'steps': steps,
    'places': [for (var i = 0; i < 40; i++) place()],
    // The events of a mouse have whole pixels in Chrome.
    'points': [
      for (var i = 0; i < 30; i++)
        [
          rng.below(rng.below(2) == 0 ? width : 200),
          _createMouseTop(rng, height),
        ],
    ],
  };
  return _canPartAccents(options, steps)
      ? _withWholeLetters(input) as Map<String, Object?>
      : input;
}

/// The same with zones between the lines, which are changed again and again. There are
/// none while the text is edited: those of VS Code then stay at the number of their
/// line, see port/notes/view.md.
Map<String, Object?> createZoneInput(Rng rng) {
  final input = createViewInput(rng);
  final lineCount = '\n'.allMatches(input['text']! as String).length + 1;
  Map<String, Object?> zone() => {
    // Most are at the top, where most of a view is.
    'line': rng.below(rng.below(3) == 0 ? lineCount + 2 : 8),
    if (rng.below(3) == 0) 'column': 1 + rng.below(80),
    if (rng.below(2) == 0)
      'lines': 1 + rng.below(3)
    else
      'pixels': _oneOf(rng, const [0, 1, 7, 30, 90, 400]),
    if (rng.below(6) == 0) 'minWidth': rng.below(2000),
    'sendsClicks': rng.below(2) == 0,
  };
  final steps = <Map<String, Object?>>[];
  var hasZones = false;
  void change({required bool isEmpty}) {
    hasZones = !isEmpty;
    steps.add({
      'zones': [
        if (!isEmpty)
          for (var n = 1 + rng.below(6); n > 0; n--) zone(),
      ],
    });
  }

  change(isEmpty: false);
  for (final step
      in (input['steps']! as List<Object?>).cast<Map<String, Object?>>()) {
    final isEdit = step.containsKey('insert') || step.containsKey('remove');
    if (isEdit && hasZones) {
      change(isEmpty: true);
    } else if (!isEdit && (!hasZones || rng.below(4) == 0)) {
      change(isEmpty: hasZones && rng.below(4) == 0);
    }
    steps.add(step);
  }
  return {...input, 'steps': steps};
}

/// The same with cursors and selections where something marks places by itself: a text
/// that is there several times is selected, in one or two places, and a cursor stands at a
/// word or a bracket. Chance alone selects such a text in one of a hundred inputs.
Map<String, Object?> createMarkInput(Rng rng) {
  final input = createViewInput(rng);
  // An accent belongs to the letter before it, where no cursor may come between.
  final word = RegExp(r'[^\s\u0301]+(?![^\s]*\u0301)');
  final bracket = RegExp(r'[{}()]');
  final lines = (input['text']! as String).split('\n');
  List<(int, Match)> find(RegExp expression) => [
    for (final (i, line) in lines.indexed)
      for (final match in expression.allMatches(line)) (i + 1, match),
  ];
  final words = find(word);
  final brackets = find(bracket);
  if (words.isEmpty) return input;

  /// Most of them near the top, where most of a view is.
  (int, Match) oneOf(List<(int, Match)> places) =>
      places[rng.below(
        rng.below(4) == 0 ? places.length : math.min(places.length, 60),
      )];
  List<int> cursorAt(int line, int offset) => [
    for (var i = 0; i < 2; i++) ...[line, offset + 1],
  ];
  List<List<int>> selections() {
    final (line, match) = oneOf(words);
    final text = match[0]!;
    switch (rng.below(6)) {
      case 0 || 1:
        return [cursorAt(line, match.start + rng.below(text.length + 1))];
      case 2 when brackets.isNotEmpty:
        return [
          for (var n = 1 + rng.below(2); n > 0; n--)
            if (oneOf(brackets) case (final line, final match))
              cursorAt(line, match.start + rng.below(2)),
        ];
      default:
        final start = rng.below(3) == 0 ? rng.below(text.length) : 0;
        final end = rng.below(3) == 0
            ? start + 1 + rng.below(text.length - start)
            : text.length;
        final selected = text.substring(start, end);
        final others = find(RegExp('${RegExp.escape(selected)}(?!\\u0301)'));
        List<int> select(int line, int from) {
          final ends = [
            [line, from + 1],
            [line, from + 1 + selected.length],
          ];
          return [
            for (final end in rng.below(4) == 0 ? ends.reversed : ends) ...end,
          ];
        }

        final (otherLine, other) = oneOf(others);
        return [
          select(line, match.start + start),
          if (rng.below(3) == 0 &&
              (otherLine != line ||
                  (other.start - match.start - start).abs() >= selected.length))
            select(otherLine, other.start),
        ];
    }
  }

  var isEdited = false;
  return {
    ...input,
    'steps': [
      {'focus': true},
      {'select': selections()},
      for (final step
          in (input['steps']! as List<Object?>)
              .cast<Map<String, Object?>>()) ...[
        step,
        // The places are those of the text at the beginning.
        if (!(isEdited |=
            step.containsKey('insert') || step.containsKey('remove'))) ...[
          {'select': selections()},
          if (rng.below(3) == 0) {'focus': rng.below(3) > 0},
        ],
      ],
    ],
  };
}

/// The same with lines that are folded and shown again, by commands and by clicks between
/// the number of a line and its text, half of them with room between the lines too.
Map<String, Object?> createFoldInput(Rng rng) {
  final input = rng.below(2) == 0 ? createViewInput(rng) : createZoneInput(rng);
  Map<String, Object?> options() => {
    'folding': rng.below(8) > 0,
    if (rng.below(2) == 0)
      'showFoldingControls': _oneOf(rng, const [
        'always',
        'never',
        'mouseover',
      ]),
    if (rng.below(4) == 0) 'foldingHighlight': rng.below(2) == 0,
    if (rng.below(4) == 0) 'unfoldOnClickAfterEndOfLine': rng.below(2) == 0,
  };
  Map<String, Object?> fold() {
    if (rng.below(3) > 0) {
      return {
        'fold': _oneOf(rng, const [
          ...['editor.foldAll', 'editor.foldAll', 'editor.unfoldAll'],
          ...['editor.foldLevel1', 'editor.foldLevel2', 'editor.foldLevel3'],
          ...['editor.fold', 'editor.unfold', 'editor.toggleFold'],
          ...['editor.foldRecursively', 'editor.foldAllExcept'],
        ]),
      };
    }
    final place = {
      'x': rng.below(rng.below(4) == 0 ? 400 : 110),
      'y': _createMouseTop(rng, input['height']! as int),
      'button': rng.below(6) == 0 ? 1 : 0,
      if (rng.below(6) == 0) 'shiftKey': true,
      if (rng.below(6) == 0) 'altKey': true,
    };
    return {
      'mouse': [
        {'kind': 'down', 'after': 1000, ...place},
        {'kind': 'up', 'after': 50, ...place},
      ],
    };
  }

  return {
    ...input,
    'options': {...input['options']! as Map<String, Object?>, ...options()},
    'steps': [
      for (final step
          in (input['steps']! as List<Object?>)
              .cast<Map<String, Object?>>()) ...[
        step,
        for (var n = rng.below(3); n > 0; n--) fold(),
        if (rng.below(8) == 0) {'options': options()},
      ],
    ],
  };
}

/// The same with a ruler beside the editor that shows where zones of lines are in the
/// text, in every other input with room between the lines too. It gets other zones and
/// another size again and again, and hears of all that moves the lines.
Map<String, Object?> createOverviewInput(Rng rng) {
  final input = rng.below(2) == 0 ? createViewInput(rng) : createZoneInput(rng);
  final lineCount = '\n'.allMatches(input['text']! as String).length + 1;
  // Some lines of the view are behind the last one of the text.
  int line() => 1 + rng.below(rng.below(3) == 0 ? lineCount * 2 : lineCount);
  List<Object?> zone() {
    final start = line();
    return [
      start,
      // Most have few lines, and some touch each other.
      if (rng.below(4) == 0) math.max(start, line()) else start + rng.below(4),
      if (rng.below(3) == 0) 1 + rng.below(20) else 0,
      _oneOf(rng, const ['#a0b0c0', '#c0b0a0', 'rgba(176, 192, 160, 0.5)']),
    ];
  }

  Map<String, Object?> overview() => {
    'overview': {
      'width': rng.below(6) == 0 ? 0 : 1 + rng.below(30),
      'height': rng.below(6) == 0 ? rng.below(10) : 50 + rng.below(500),
      'zones': [for (var n = rng.below(8); n > 0; n--) zone()],
    },
  };
  return {
    ...input,
    'steps': [
      overview(),
      for (final step in input['steps']! as List<Object?>) ...[
        step,
        if (rng.below(4) == 0) overview(),
      ],
    ],
  };
}

/// The same with widgets at places in the text and of the editor, in every other input
/// with zones too. There are none while the text is edited: those of VS Code then stay
/// at the number of their line, see port/notes/view.md.
Map<String, Object?> createWidgetInput(Rng rng) {
  final input =
      _withWholeLetters(
            rng.below(2) == 0 ? createViewInput(rng) : createZoneInput(rng),
          )!
          as Map<String, Object?>;
  final lineCount = '\n'.allMatches(input['text']! as String).length + 1;
  final width = input['width']! as int;
  final height = input['height']! as int;
  // The port makes none larger than the room, see port/notes/view.md, VS Code only one in
  // the text not wider. The window has more than 1200 by 800 pixels.
  Map<String, Object?> size({
    required bool isInText,
    required bool overflows,
  }) => {
    'width': math.min(
      _oneOf(rng, const [1, 20, 90, 200, 1000]) + rng.below(30),
      isInText
          ? 2000
          : overflows
          ? 1200
          : width,
    ),
    'height': math.min(
      1 + rng.below(rng.below(3) == 0 ? 300 : 90),
      overflows ? 300 : height ~/ 2,
    ),
    if (overflows) 'overflows': true,
  };
  Map<String, Object?> placeInText({required bool overflows}) {
    // Most are at the top, where most of a view is.
    final line = 1 + rng.below(rng.below(3) == 0 ? lineCount + 2 : 10);
    int column() => 1 + rng.below(rng.below(3) == 0 ? 80 : 20);
    return {
      'at': rng.below(12) == 0 ? null : [line, column()],
      if (rng.below(3) == 0)
        'other': [rng.below(5) == 0 ? line + 1 : line, column()],
      'preference': _oneOf(rng, [
        const [1],
        const [2],
        const [1, 2],
        const [2, 1],
        // Has another place in VS Code when it overflows, see port/notes/view.md
        if (!overflows) ...const [
          [1, 0],
          [2, 0],
          [0],
        ],
      ]),
      if (rng.below(3) == 0) 'affinity': rng.below(5),
    };
  }

  Object? placeInEditor() => switch (rng.below(5)) {
    0 => null,
    // The minimap and the scrollbar are at the right. The one in the middle has
    // another place at the side, see port/notes/view.md.
    < 3 && final corner => {'corner': corner - 1},
    _ => {'left': rng.below(width), 'top': rng.below(height)},
  };
  final steps = <Map<String, Object?>>[];
  // Whether each overflows the editor
  var [content, overlay] = [<bool>[], <bool>[]];
  void change({required bool isEmpty}) {
    [content, overlay] = [
      for (final count in [
        if (isEmpty) ...[0, 0] else ...[1 + rng.below(5), rng.below(3)],
      ])
        [for (var i = 0; i < count; i++) rng.below(3) == 0],
    ];
    steps.add({
      'widgets': {
        'content': [
          for (final overflows in content)
            {
              ...placeInText(overflows: overflows),
              ...size(isInText: true, overflows: overflows),
              'focusesText': rng.below(2) == 0,
            },
        ],
        'overlay': [
          for (final overflows in overlay)
            {
              'place': placeInEditor(),
              ...size(isInText: false, overflows: overflows),
              if (rng.below(4) == 0) 'minWidth': rng.below(2000),
            },
        ],
        'margin': [
          if (!isEmpty)
            for (var i = rng.below(4); i > 0; i--)
              {
                'line': 1 + rng.below(math.min(lineCount, 12)),
                'lineCount': rng.below(3) == 0 ? 1 + rng.below(8) : 1,
                'lane': 1 + rng.below(3),
                'zIndex': rng.below(3),
              },
        ],
      },
    });
  }

  void move() {
    final index = rng.below(content.length);
    steps.add({
      'place': {
        'content': [
          {'index': index, ...placeInText(overflows: content[index])},
        ],
        'overlay': [
          if (overlay.isNotEmpty)
            {'index': rng.below(overlay.length), 'place': placeInEditor()},
        ],
      },
    });
  }

  change(isEmpty: false);
  for (final step
      in (input['steps']! as List<Object?>).cast<Map<String, Object?>>()) {
    final isEdit = step.containsKey('insert') || step.containsKey('remove');
    if (isEdit) {
      if (content.isNotEmpty) {
        change(isEmpty: true);
      }
    } else if (content.isEmpty || rng.below(4) == 0) {
      change(isEmpty: false);
    } else if (rng.below(3) == 0) {
      move();
    }
    steps.add(step);
  }
  return {
    ...input,
    // Those that overflow have room at each side of the editor.
    'left': rng.below(300),
    'top': rng.below(300),
    'steps': steps,
  };
}

/// Two editors that show the same text, in different sizes and with different options.
/// A user types into both, and often a listener of one of them adds a line or scrolls
/// in the middle of that.
Map<String, Object?> createPairInput(Rng rng) {
  // A text that an edit has moved can part a letter from its accent.
  final input =
      _withWholeLetters(createViewInput(rng))! as Map<String, Object?>;
  final lineCount = '\n'.allMatches(input['text']! as String).length + 1;
  Map<String, Object?> options() => {
    'lineHeight': 26 + rng.below(8),
    ..._options(rng, hasCursorText: false),
  };
  List<Object?> selections() => [
    for (var n = _oneOf(rng, const [1, 1, 3]); n > 0; n--)
      [
        for (final line in [
          1 + rng.below(lineCount),
          1 + rng.below(lineCount),
        ]) ...[line, 1 + rng.below(20)],
      ],
  ];
  String which() => _oneOf(rng, const ['first', 'other']);
  Map<String, Object?> type() => {
    'type': {
      'into': which(),
      'text': _oneOf(rng, const ['x', '\n', '\n', 'a\nb\n', 'Việt ']),
    },
    if (rng.below(3) > 0)
      'reply': {
        'from': which(),
        'on': _oneOf(rng, const ['size', 'size', 'cursor', 'content']),
        if (rng.below(3) == 0) ...{
          'scroll': which(),
          'top': rng.below(lineCount * 30 + 50),
        } else ...{
          // Mostly above what is in view
          'line': rng.below(3) == 0 ? 1 + rng.below(lineCount) : 1,
          'text': _oneOf(rng, const ['new\n', 'y', 'one\ntwo\n']),
        },
      },
  };
  return {
    ...input,
    'other': {
      'width': 200 + rng.below(500),
      'height': 100 + rng.below(300),
      'options': {...input['options']! as Map<String, Object?>, ...options()},
    },
    'steps': [
      for (final step
          in (input['steps']! as List<Object?>).cast<Map<String, Object?>>())
        if (step.keys.any(
          const {'scrollTop', 'select', 'focus', 'options', 'reveal'}.contains,
        )) ...[
          step,
          {
            'other': switch (rng.below(4)) {
              0 => {'select': selections()},
              1 => {'options': options()},
              _ => {'scrollTop': rng.below(lineCount * 30 + 50)},
            },
          },
          for (var n = 1 + rng.below(2); n > 0; n--) type(),
        ],
      type(),
    ],
  };
}

/// Where the mouse is in an editor of this [height], in pixels. Not in the first
/// rows: when only the last pixels of a line are left there, VS Code can find the
/// next line, see port/notes/view.md.
int _createMouseTop(Rng rng, int height) => 5 + rng.below(height - 5);

/// Some clicks and drags in an editor of this size, with the frames that come
/// meanwhile.
List<Map<String, Object?>> _createMouseSteps(Rng rng, int width, int height) {
  final steps = <Map<String, Object?>>[];
  var place = (0, 0);
  for (var i = 1 + rng.below(4); i > 0; i--) {
    if (steps.isEmpty || rng.below(3) == 0) {
      place = (
        rng.below(rng.below(2) == 0 ? width : 200),
        _createMouseTop(rng, height),
      );
    }
    if (rng.below(4) == 0) {
      final kind = _oneOf(rng, const ['tap', 'drag', 'hold']);
      steps.add({
        'kind': kind,
        // Two taps are not the same on both sides.
        'after': 1000,
        'x': place.$1,
        'y': place.$2,
        'button': 0,
        if (kind == 'drag')
          'by': [
            // The first is one for a drag in any case.
            [0, rng.below(2) == 0 ? -40 : 40],
            for (var i = rng.below(5); i > 0; i--)
              [rng.below(60) - 30, rng.below(120) - 60],
          ],
      });
      continue;
    }
    final held = {
      'button': rng.below(8) == 0 ? 1 : 0,
      for (final key in const ['altKey', 'ctrlKey', 'metaKey', 'shiftKey'])
        if (rng.below(8) == 0) key: true,
    };
    void add(String kind, (int, int) place, int after) => steps.add({
      'kind': kind,
      'after': after,
      'x': place.$1,
      'y': place.$2,
      ...held,
    });

    // Most are double clicks. The button was let go 20 milliseconds before, so that
    // the last two are at the limit and past it.
    add('down', place, _oneOf(rng, const [50, 50, 200, 380, 381]));
    for (var i = _oneOf(rng, const [0, 0, 1, 2, 3]); i > 0; i--) {
      final to = rng.below(3) == 0
          ? (rng.below(width), _createMouseTop(rng, height))
          // Past one of the edges, or two
          : (
              rng.below(width + 200) - 100,
              _oneOf(rng, [
                -1 - rng.below(100),
                height + rng.below(100),
                _createMouseTop(rng, height),
              ]),
            );
      // At once: the port begins to count the time for the scrolling with it, VS
      // Code perhaps with the picture before.
      add('move', to, 0);
      for (var i = rng.below(4); i > 0; i--) {
        add('frame', to, _oneOf(rng, const [8, 16, 17, 100]));
      }
    }
    add('up', place, 20);
  }
  return steps;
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
