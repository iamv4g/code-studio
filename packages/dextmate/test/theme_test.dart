import 'package:dextmate/src/encoded_token_attributes.dart';
import 'package:dextmate/src/grammar/scope.dart';
import 'package:dextmate/src/theme.dart';
import 'package:test/test.dart';

ThemeRule _ruleOf(Map<String, Object?> style) => RawTheme({
  'settings': [
    {'settings': style},
  ],
}).rules.single;

TokenTheme _theme(Map<String, Map<String, Object?>> settings) =>
    TokenTheme.parse(
      RawTheme({
        'settings': [
          for (final MapEntry(:key, :value) in settings.entries)
            {'scope': key, 'settings': value},
        ],
      }),
    );

Scope _scope(String names) => Scope.root('source', const []).push(names);

void main() {
  test('takes what has a wrong type as if it was not there', () {
    expect(const RawTheme({}).rules, isEmpty);
    expect(const RawTheme({'settings': 'none'}).rules, isEmpty);
    final rules = const RawTheme({
      'settings': [
        null,
        {'scope': 'a'},
        {'scope': 'b', 'settings': <String, Object?>{}},
        {
          'scope': ['c', 1, 'd'],
          'settings': <String, Object?>{},
        },
        {'scope': 1, 'settings': <String, Object?>{}},
      ],
    }).rules;
    expect(
      [for (final rule in rules) (rule.scope, rule.index)],
      [('b', 2), ('c', 3), ('d', 3), ('', 4)],
    );
    final rule = _ruleOf({
      'fontStyle': 1,
      'foreground': 2,
      'background': null,
      'fontFamily': 3,
      'fontSize': '4',
      'lineHeight': true,
    });
    expect(rule.fontStyle, FontStyle.notSet);
    expect(rule.foreground, isNull);
    expect(rule.background, isNull);
    expect(rule.fontFamily, isNull);
    expect(rule.fontSize, isNull);
    expect(rule.lineHeight, isNull);
  });

  test('reads fonts, for which an empty text and 0 say nothing', () {
    final rule = _ruleOf({
      'fontFamily': 'Mono',
      'fontSize': 1.5,
      'lineHeight': 2,
    });
    expect((rule.fontFamily, rule.fontSize, rule.lineHeight), ('Mono', 1.5, 2));
    final empty = _ruleOf({'fontFamily': '', 'fontSize': 0, 'lineHeight': 0});
    expect(
      (empty.fontFamily, empty.fontSize, empty.lineHeight),
      (null, null, null),
    );
  });

  test('reads colors with 3, 4, 6 and 8 digits', () {
    for (final color in ['#aB1', '#abcd', '#12aBcd', '#12345678']) {
      expect(_ruleOf({'foreground': color}).foreground, color);
    }
    for (final color in ['', 'red', '#ab', '#abcde', '#1234567', '#abg']) {
      expect(_ruleOf({'foreground': color}).foreground, isNull, reason: color);
    }
  });

  test('has a color for all that it says nothing of', () {
    final theme = TokenTheme.parse(const RawTheme({}));
    expect(theme.colorMap, [null, '#000000', '#FFFFFF']);
    expect(theme.defaults.fontStyle, FontStyle.none);
    expect(theme.defaults.foreground, 1);
    expect(theme.defaults.background, 2);
    final style = theme.match(_scope('a'));
    expect(style.fontStyle, FontStyle.notSet);
    expect((style.foreground, style.background), (0, 0));
  });

  test('a scope without a font of its own has that of the whole text', () {
    final theme = _theme({
      '': {'fontFamily': 'Mono', 'fontSize': 1.5, 'lineHeight': 2},
      'a': {'fontFamily': 'Serif'},
    });
    (Object?, Object?, Object?) fontOf(StyleAttributes style) =>
        (style.fontFamily, style.fontSize, style.lineHeight);
    expect(fontOf(theme.defaults), ('Mono', 1.5, 2));
    expect(fontOf(theme.match(_scope('a'))), ('Serif', 1.5, 2));
    expect(fontOf(theme.match(_scope('b'))), ('Mono', 1.5, 2));
  });

  test('gives the colors the numbers of a color map', () {
    const theme = RawTheme({
      'settings': [
        {
          'settings': {'foreground': '#aaaaaa', 'background': '#bbbbbb'},
        },
        {
          'scope': 'a',
          'settings': {'foreground': '#CCCCCC'},
        },
      ],
    });
    const colorMap = [null, '#cccccc', '#BBBBBB', '#AAAAAA'];
    final result = TokenTheme.parse(theme, colorMap: colorMap);
    expect(result.colorMap, colorMap);
    expect(result.defaults.foreground, 3);
    expect(result.defaults.background, 2);
    expect(result.match(_scope('a')).foreground, 1);
    // The first place means no color, so that nothing can be there.
    for (final colorMap in [
      const <String?>[],
      colorMap.sublist(0, 3),
      colorMap.sublist(1),
    ]) {
      expect(
        () => TokenTheme.parse(theme, colorMap: colorMap),
        throwsArgumentError,
      );
    }
  });

  test('nobody can change the color map', () {
    final colorMap = TokenTheme.parse(const RawTheme({})).colorMap;
    expect(() => colorMap.add('#111111'), throwsUnsupportedError);
  });

  test('of rules with other scopes around them the most exact one counts', () {
    final theme = _theme({
      'x a': {'foreground': '#000001'},
      'x.y a': {'foreground': '#000002'},
      'x x a': {'foreground': '#000003'},
      'a': {'foreground': '#000004'},
      '> a': {'foreground': '#000005'},
      'x > a': {'foreground': '#000006'},
      'a >': {'foreground': '#000007'},
    });
    String? colorOf(String names) =>
        theme.colorMap[theme.match(_scope(names)).foreground];
    expect(colorOf('a'), '#000004');
    expect(colorOf('x z a'), '#000001');
    expect(colorOf('x a'), '#000006');
    expect(colorOf('x.y z a'), '#000002');
    expect(colorOf('x x z a'), '#000003');
    expect(colorOf('x z x z a'), '#000003');
    expect(colorOf('xx a'), '#000004');
  });

  test('a rule takes what it leaves open from that for the scope alone', () {
    // Also when that comes later in the theme.
    final theme = _theme({
      'x a': {'foreground': '#000001'},
      'a': {'fontStyle': 'bold'},
    });
    final style = theme.match(_scope('x a'));
    expect(theme.colorMap[style.foreground], '#000001');
    expect(style.fontStyle, FontStyle.bold);
  });

  test('a more exact scope counts more than what is around it', () {
    final theme = _theme({
      'x a': {'foreground': '#000001'},
      'y a.b': {'foreground': '#000002'},
    });
    final style = theme.match(_scope('y x a.b'));
    expect(theme.colorMap[style.foreground], '#000002');
  });

  test('of equally exact rules the first one in the alphabet counts', () {
    final theme = _theme({
      'y a': {'foreground': '#000001'},
      'x a': {'foreground': '#000002'},
      'z a': {'foreground': '#000003'},
    });
    final style = theme.match(_scope('x y z a'));
    expect(theme.colorMap[style.foreground], '#000002');
  });

  test('a rule with a > looks at 1000 scopes and no more', () {
    final theme = _theme({
      'x > a': {'foreground': '#000001'},
      'x b > a': {'foreground': '#000002'},
    });
    String? colorOf(int others) {
      final names = 'x ${'p ' * others}b a';
      return theme.colorMap[theme.match(_scope(names)).foreground];
    }

    expect(colorOf(0), '#000002');
    expect(colorOf(1000), '#000002');
    expect(colorOf(1001), isNull);
  });

  test('rules that are in no real order are sorted as in VS Code', () {
    // The third one is less exact than the first and the last, whose names are
    // longer, and as exact as the second one.
    final theme = _theme({
      'meta.v meta.b meta.a string': {'foreground': '#000001'},
      'meta.w meta.b meta.a string': {'foreground': '#000002'},
      'meta.b > meta.c string': {'foreground': '#000003'},
      'meta.long meta.b meta.d string': {'foreground': '#000004'},
    });
    final style = theme.match(
      _scope('meta.w meta.long meta.b meta.a meta.d string'),
    );
    expect(theme.colorMap[style.foreground], '#000004');
  });

  test('in a color map a color in capitals wins', () {
    int idOf(List<String?> colors) => ColorMap(colors).idOf('#aaaaaa');
    expect(idOf([null, '#AAAAAA', '#aaaaaa']), 1);
    expect(idOf([null, '#aaaaaa', '#AAAAAA']), 2);
    expect(idOf([null, '#AAAAAA', '#AAAAAA']), 2);
    expect(idOf([null, '#aaaaaa', '#aaaaaa']), 2);
  });

  test('scopes can begin and end with a dot, or have two', () {
    final theme = _theme({
      'a.': {'foreground': '#000001'},
      'a..b': {'foreground': '#000002'},
      '.c': {'foreground': '#000003'},
    });
    String? colorOf(String names) =>
        theme.colorMap[theme.match(_scope(names)).foreground];
    expect(colorOf('a'), '#000001');
    expect(colorOf('a.b'), '#000001');
    expect(colorOf('a..b'), '#000002');
    expect(colorOf('.c'), '#000003');
    expect(colorOf('c'), isNull);
  });
}
