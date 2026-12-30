import 'package:avide_textmate/avide_textmate.dart';
import 'package:test/test.dart';

import 'editor.dart';

Map<String, Object?> _rule(Object? scope, String foreground) => {
  'scope': ?scope,
  'settings': {'foreground': foreground},
};

/// The colors of the scopes `a` and `b`, and of the text without a rule.
List<String?> _colors(List<Map<String, Object?>> files) {
  final theme = TextMateTheme(
    files,
    foreground: color('#010101'),
    background: color('#02020280'),
  );
  final TextMateTheme(:tokenTheme, :colorMap) = theme;
  return [
    for (final name in ['a', 'b'])
      switch (tokenTheme.rulesFor(name).first.style.foreground) {
        0 => null,
        final id => colorMap[id].formatHexA(),
      },
    colorMap[tokenTheme.defaults.foreground].formatHexA(),
    colorMap[tokenTheme.defaults.background].formatHexA(),
  ];
}

void main() {
  const around = ['#010101ff', '#02020280'];

  test('a file counts more than those that it includes', () {
    expect(
      _colors([
        {
          'tokenColors': [_rule('a', '#aa0000'), _rule('b', '#bb0000')],
        },
        {
          'tokenColors': [_rule('b', '#00bb00')],
        },
      ]),
      ['#aa0000ff', '#00bb00ff', ...around],
    );
  });

  test('takes the rules of a theme of TextMate', () {
    expect(
      _colors([
        {
          'settings': [
            _rule(['a', 'b'], '#abc'),
          ],
        },
      ]),
      ['#aabbccff', '#aabbccff', ...around],
    );
    // As in VS Code only one of them counts.
    expect(
      _colors([
        {
          'settings': [_rule('a', '#aa0000')],
          'tokenColors': [_rule('b', '#bb0000')],
        },
      ]),
      ['#aa0000ff', null, ...around],
    );
  });

  test('a color of the editor and the same one in a rule are one', () {
    final theme = TextMateTheme(
      [
        {
          'tokenColors': [_rule('a', '#010101'), _rule('b', '#020202')],
        },
      ],
      foreground: color('#010101'),
      background: color('#020202'),
    );
    // The first one stands for none.
    expect(theme.colorMap, hasLength(3));
  });

  test('a color has one number, however it is written', () {
    final theme = TextMateTheme(
      [
        {
          'tokenColors': [
            _rule('a', '#ABC'),
            _rule('b', '#aabbcc'),
            _rule('c', '#AABBCCff'),
            _rule('d', '#abcF'),
          ],
        },
      ],
      foreground: color('#010101'),
      background: color('#020202'),
    );
    expect(theme.colorMap, hasLength(4));
    expect(theme.colorMap.last.formatHex(), '#aabbcc');
    for (final name in ['a', 'b', 'c', 'd']) {
      expect(
        theme.tokenTheme.rulesFor(name).first.style.foreground,
        3,
        reason: name,
      );
    }
  });

  test('what is no color gives none, and the rest of its rule counts', () {
    for (final wrong in ['red', '#ab', '#abcde', '#abcdefa', '#abcdefg', '']) {
      expect(
        _colors([
          {
            'tokenColors': [_rule('a', wrong), _rule('b', '#bb0000')],
          },
        ]),
        [null, '#bb0000ff', ...around],
        reason: wrong,
      );
    }
    final bold = TextMateTheme(
      [
        {
          'tokenColors': [
            {
              'scope': 'a',
              'settings': {'foreground': 1, 'fontStyle': 'bold'},
            },
          ],
        },
      ],
      foreground: color('#010101'),
      background: color('#020202'),
    );
    final style = bold.tokenTheme.rulesFor('a').first.style;
    expect(style.fontStyle, isNot(bold.tokenTheme.defaults.fontStyle));
    expect(style.foreground, 0);
  });

  test('what has no scope does not count, and neither what is no rule', () {
    expect(
      _colors([
        {
          'tokenColors': [
            _rule(null, '#aa0000'),
            _rule('', '#aa0000'),
            'a',
            {'scope': 'a'},
            _rule(1, '#aa0000'),
            _rule('b', '#bb000080'),
          ],
        },
        {'tokenColors': 'other.tmTheme'},
        {},
      ]),
      [null, '#bb000080', ...around],
    );
  });
}
