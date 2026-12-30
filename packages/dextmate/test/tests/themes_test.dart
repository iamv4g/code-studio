// Upstream: upstream_packages/vscode-textmate/src/tests/themes.test.ts
import 'dart:convert';

import 'package:dextmate/src/encoded_token_attributes.dart';
import 'package:dextmate/src/grammar/grammar.dart';
import 'package:dextmate/src/grammar/line_state.dart';
import 'package:dextmate/src/grammar/scope.dart';
import 'package:dextmate/src/grammar/state_difference.dart';
import 'package:dextmate/src/grammar/token_encoder.dart';
import 'package:dextmate/src/packed_grammar.dart';
import 'package:dextmate/src/plist.dart';
import 'package:dextmate/src/registry.dart';
import 'package:dextmate/src/theme.dart';
import 'package:dextmate/src/utils.dart';
import 'package:test/test.dart';

import '../read_upstream.dart'
    if (dart.library.js_interop) '../read_upstream_web.dart';

typedef _Json = Map<String, Object?>;

const _kCases = 'vscode-textmate/test-cases/themes';

/// The files of each theme. The settings of the second one come first.
const _kThemes = {
  'abyss': ['Abyss.tmTheme'],
  'dark_vs': ['dark_vs.json'],
  'light_vs': ['light_vs.json'],
  'hc_black': ['hc_black.json'],
  'dark_plus': ['dark_plus.json', 'dark_vs.json'],
  'light_plus': ['light_plus.json', 'light_vs.json'],
  'kimbie_dark': ['Kimbie_dark.tmTheme'],
  'monokai': ['Monokai.tmTheme'],
  'monokai_dimmed': ['dimmed-monokai.tmTheme'],
  'quietlight': ['QuietLight.tmTheme'],
  'red': ['red.tmTheme'],
  'solarized_dark': ['Solarized-dark.tmTheme'],
  'solarized_light': ['Solarized-light.tmTheme'],
  'tomorrow_night_blue': ['Tomorrow-Night-Blue.tmTheme'],
};

// They are the files of a folder. They are written here because a browser reads the
// files only while a test runs.
const _kFiles = [
  '12750.html',
  '13448.html',
  '14119.less',
  'COMMIT_EDITMSG',
  'Dockerfile',
  'basic.java',
  'git-rebase-todo',
  'issue-1550.yaml',
  'issue-4008.yaml',
  'issue-6303.yaml',
  'makefile',
  'test-13777.go',
  'test-4287.jade',
  'test-6611.rs',
  'test-7115.xml',
  'test-brackets.tsx',
  'test-cssvariables.less',
  'test-cssvariables.scss',
  'test-function-inv.ts',
  'test-issue11.ts',
  'test-issue5431.ts',
  'test-issue5465.ts',
  'test-issue5566.ts',
  'test-keywords.ts',
  'test-members.ts',
  'test-object-literals.ts',
  'test-regex.coffee',
  'test-strings.ts',
  'test-this.ts',
  'test-variables.css',
  'test.bat',
  'test.c',
  'test.cc',
  'test.clj',
  'test.coffee',
  'test.cpp',
  'test.cshtml',
  'test.css',
  'test.diff',
  'test.fs',
  'test.go',
  'test.groovy',
  'test.handlebars',
  'test.hbs',
  'test.html',
  'test.ini',
  'test.js',
  'test.json',
  'test.jsx',
  'test.less',
  'test.lua',
  'test.m',
  'test.md',
  'test.php',
  'test.pl',
  'test.ps1',
  'test.py',
  'test.r',
  'test.rb',
  'test.rs',
  'test.scss',
  'test.sh',
  'test.shader',
  'test.sql',
  'test.swift',
  'test.ts',
  'test.vb',
  'test.xml',
  'test.yaml',
  'test2.pl',
  'test6916.js',
  'tsconfig.json',
];

/// What upstream has in `resolver.ts`: which grammar is for which file.
class _Languages(List<_Json> languages, final List<_Json> _grammars) {
  final Map<String, int> _ids = {
    for (final (index, language) in languages.indexed)
      language['id']! as String: index + 1,
  };
  final List<_Json> _languages = languages;

  late final GrammarRegistry registry = GrammarRegistry(
    read: _grammarOf,
    onInvalid: (error) => fail('$error'),
  );

  /// The same with the grammars as packs, and no text of one that is there.
  late final GrammarRegistry packed = GrammarRegistry(
    readPacked: (scopeName) async => switch (await _grammarOf(scopeName)) {
      final text? => packGrammar(text),
      null => null,
    },
    read: (scopeName) async => await _grammarOf(scopeName) == null
        ? null
        : fail('$scopeName has a pack'),
    onUnusablePack: (scopeName, error) => fail('$scopeName: $error'),
  );

  Future<String?> _grammarOf(String scopeName) async {
    final grammar = _grammars
        .where((grammar) => grammar['scopeName'] == scopeName)
        .firstOrNull;
    return grammar == null ? null : _read('${grammar['path']}');
  }

  /// The scope of the grammar for a file, and what goes with it.
  (String, GrammarConfiguration) of(String file) {
    final dot = file.lastIndexOf('.');
    final language =
        (dot > 0 ? _find('extensions', file.substring(dot)) : null) ??
        _find('filenames', file)!;
    final grammar = _grammars.firstWhere(
      (grammar) => grammar['language'] == language,
    );
    final embedded = grammar['embeddedLanguages'] as _Json? ?? const {};
    return (
      grammar['scopeName']! as String,
      GrammarConfiguration(
        languageId: _ids[language]!,
        embeddedLanguages: {
          for (final MapEntry(:key, :value) in embedded.entries)
            key: ?_ids[value],
        },
      ),
    );
  }

  String? _find(String key, String value) =>
      _languages
              .where(
                (language) => (language[key] as List<Object?>? ?? const [])
                    .contains(value),
              )
              .firstOrNull?['id']
          as String?;
}

/// The files that were read, by their paths.
final Map<String, String> _files = {};

/// Reads all of [names] at once. In a browser each reading starts an isolate, and
/// some grammars include dozens of others.
Future<void> _readAll(Iterable<String> names) async =>
    _files.addAll(await readUpstream([...names.map(_pathOf).toSet()]));

// Some names have a blank, which the path of a URI would have as `%20`.
String _pathOf(String name) =>
    Uri.parse('$_kCases/').resolve(name).pathSegments.join('/');

String _read(String name) => _files[_pathOf(name)]!;

_Json _readTheme(List<String> files) {
  final themes = [
    for (final file in files)
      switch (_read(file)) {
        final text when file.endsWith('.json') => jsonDecode(text) as _Json,
        final text => readPropertyList(text)! as _Json,
      },
  ];
  return {
    'settings': [
      for (final theme in themes.reversed)
        ...theme['settings']! as List<Object?>,
    ],
  };
}

final _lineEnd = RegExp(r'\r\n|\r|\n');

/// The texts of [lines] with their colors, as in `themedTokenizer.ts`.
List<_Json> _tokenizeWithTheme(
  TokenTheme theme,
  List<TokenizedLine> lines,
  GrammarConfiguration language,
) {
  final encoder = TokenEncoder(theme, language);
  final colorMap = theme.colorMap;
  return [
    for (final line in lines)
      if (encoder.encode(line).tokens case final tokens)
        for (var i = 0; i < tokens.length; i += 2)
          if (line.text.substring(
                tokens[i],
                i + 2 < tokens.length ? tokens[i + 2] : line.text.length,
              )
              case final text when text.isNotEmpty)
            {
              'content': text,
              'color':
                  colorMap[EncodedTokenAttributes(tokens[i + 1]).foreground],
            },
  ];
}

/// Between two lines the state is taken apart and put together again.
List<TokenizedLine> _tokenize(Grammar grammar, String text) {
  final result = <TokenizedLine>[];
  LineState? state;
  for (final line in text.split(_lineEnd)) {
    final tokenized = grammar.tokenizeLine(line, state);
    expect(tokenized.isGivenUp, isFalse);
    result.add(tokenized);
    state = state == null
        ? tokenized.state
        : StateDifference.between(state, tokenized.state).applyTo(state);
  }
  return result;
}

List<Object> _scopesOf(List<TokenizedLine> lines) => [
  for (final line in lines)
    for (final token in line.tokens) (token.start, token.scope.names.join(' ')),
];

TokenTheme _theme(List<Map<String, Object?>> settings) =>
    TokenTheme.parse(RawTheme({'settings': settings}));

Scope _scope(List<String> names) => names
    .skip(1)
    .fold(Scope.root(names.first, const []), (scope, name) => scope.push(name));

/// The words of a theme for a style, in the order of upstream.
String _fontStyleToString(FontStyle style) {
  if (style == FontStyle.notSet) return 'not set';
  final words = [
    if (style.contains(.italic)) 'italic',
    if (style.contains(.bold)) 'bold',
    if (style.contains(.underline)) 'underline',
    if (style.contains(.strikethrough)) 'strikethrough',
  ];
  return words.isEmpty ? 'none' : words.join(' ');
}

Object _describeStyle(StyleAttributes style) => [
  _fontStyleToString(style.fontStyle),
  style.foreground,
  style.background,
  style.fontFamily,
  style.fontSize,
  style.lineHeight,
];

Object _describeRule(ThemeRule rule) => [
  rule.scope,
  rule.parentScopes,
  rule.index,
  _fontStyleToString(rule.fontStyle),
  rule.foreground,
  rule.background,
  rule.fontFamily,
  rule.fontSize,
  rule.lineHeight,
];

Object _describeNodeRule(NodeRule rule) => [
  rule.scopeDepth,
  rule.parentScopes,
  _describeStyle(rule.style),
];

Object _describeNode(ThemeNode node) => [
  _describeNodeRule(node.main),
  node.rulesWithParents.map(_describeNodeRule).toList(),
  {
    for (final MapEntry(:key, :value) in node.children.entries)
      key: _describeNode(value),
  },
];

/// Upstream compares only the color maps, because it takes the rest of what it
/// expects from what it found.
void _expectTheme(
  TokenTheme actual,
  ColorMap colorMap,
  StyleAttributes defaults,
  ThemeNode root,
) {
  expect(actual.colorMap, colorMap.colors);
  expect(_describeStyle(actual.defaults), _describeStyle(defaults));
  expect(_describeNode(actual.root), _describeNode(root));
}

void _expectRules(RawTheme theme, List<ThemeRule> expected) => expect(
  theme.rules.map(_describeRule).toList(),
  expected.map(_describeRule).toList(),
);

void main() {
  late final _Languages languages;
  final themes = <String, TokenTheme>{};

  setUpAll(() async {
    const lists = ['languages.json', 'grammars.json'];
    await _readAll(lists);
    final [languageList, grammarList] = [
      for (final name in lists)
        (jsonDecode(_read(name)) as List<Object?>).cast<_Json>(),
    ];
    languages = _Languages(languageList, grammarList);
    await _readAll([
      for (final grammar in grammarList) '${grammar['path']}',
      for (final files in _kThemes.values) ...files,
      for (final file in _kFiles) ...['tests/$file', 'tests/$file.result'],
      ...['fixtures/test1.ts', 'fixtures/test2.ts'],
    ]);
    for (final MapEntry(:key, :value) in _kThemes.entries) {
      themes[key] = TokenTheme.parse(RawTheme(_readTheme(value)));
    }
  });

  for (final file in _kFiles) {
    test(file, () async {
      final (scopeName, language) = languages.of(file);
      final grammar = (await languages.registry.load(scopeName))!;
      final lines = _tokenize(grammar, _read('tests/$file'));
      final expected = jsonDecode(_read('tests/$file.result')) as _Json;
      expect(expected.keys, _kThemes.keys);
      for (final MapEntry(key: name, value: theme) in themes.entries) {
        expect(
          _tokenizeWithTheme(theme, lines, language),
          expected[name],
          reason: name,
        );
      }
      final packed = (await languages.packed.load(scopeName))!;
      expect(
        _scopesOf(_tokenize(packed, _read('tests/$file'))),
        _scopesOf(lines),
      );
    });
  }

  // Upstream only prints how long these take, see port/notes/speed.md.
  Future<void> testTokenizationTime(String file) async {
    final grammar = (await languages.registry.load('source.ts'))!;
    final lines = _tokenize(grammar, _read('fixtures/$file'));
    final encoder = TokenEncoder(
      themes['dark_vs']!,
      const GrammarConfiguration(),
    );
    for (final line in lines) {
      expect(encoder.encode(line).tokens, isNotEmpty);
    }
  }

  test(
    'Tokenize test1.ts with TypeScript grammar and dark_vs theme',
    () => testTokenizationTime('test1.ts'),
  );

  test(
    'Tokenize test2.ts with TypeScript grammar and dark_vs theme',
    () => testTokenizationTime('test2.ts'),
  );

  test('Theme matching gives higher priority to deeper matches', () {
    final theme = _theme([
      {
        'settings': {'foreground': '#100000', 'background': '#200000'},
      },
      {
        'scope': 'punctuation.definition.string.begin.html',
        'settings': {'foreground': '#300000'},
      },
      {
        'scope': 'meta.tag punctuation.definition.string',
        'settings': {'foreground': '#400000'},
      },
    ]);
    final actual = theme.match(
      _scope(['punctuation.definition.string.begin.html']),
    );
    expect(theme.colorMap[actual.foreground], '#300000');
  });

  test('Theme matching gives higher priority to parent matches 1', () {
    final theme = _theme([
      {
        'settings': {'foreground': '#100000', 'background': '#200000'},
      },
      {
        'scope': 'c a',
        'settings': {'foreground': '#300000'},
      },
      {
        'scope': 'd a.b',
        'settings': {'foreground': '#400000'},
      },
      {
        'scope': 'a',
        'settings': {'foreground': '#500000'},
      },
    ]);

    final map = theme.colorMap;

    expect(map[theme.match(_scope(['d', 'a.b'])).foreground], '#400000');
  });

  test('Theme matching gives higher priority to parent matches 2', () {
    final theme = _theme([
      {
        'settings': {'foreground': '#100000', 'background': '#200000'},
      },
      {
        'scope': 'meta.tag entity',
        'settings': {'foreground': '#300000'},
      },
      {
        'scope': 'meta.selector.css entity.name.tag',
        'settings': {'foreground': '#400000'},
      },
      {
        'scope': 'entity',
        'settings': {'foreground': '#500000'},
      },
    ]);

    final result = theme.match(
      _scope([
        'text.html.cshtml',
        'meta.tag.structure.any.html',
        'entity.name.tag.structure.any.html',
      ]),
    );

    final colorMap = theme.colorMap;
    expect(colorMap[result.foreground], '#300000');
  });

  group('Theme matching can match', () {
    final theme = _theme([
      {
        'settings': {'foreground': '#F8F8F2', 'background': '#272822'},
      },
      {
        'scope': 'source, something',
        'settings': {'background': '#100000'},
      },
      {
        'scope': ['bar', 'baz'],
        'settings': {'background': '#200000'},
      },
      {
        'scope': 'source.css selector bar',
        'settings': {'fontStyle': 'bold'},
      },
      {
        'scope': 'constant',
        'settings': {'fontStyle': 'italic', 'foreground': '#300000'},
      },
      {
        'scope': 'constant.numeric',
        'settings': {'foreground': '#400000'},
      },
      {
        'scope': 'constant.numeric.hex',
        'settings': {'fontStyle': 'bold'},
      },
      {
        'scope': 'constant.numeric.oct',
        'settings': {'fontStyle': 'bold italic underline'},
      },
      {
        'scope': 'constant.numeric.dec',
        'settings': {'fontStyle': '', 'foreground': '#500000'},
      },
      {
        'scope': 'storage.object.bar',
        'settings': {'fontStyle': '', 'foreground': '#600000'},
      },
    ]);

    final map = theme.colorMap;

    Map<String, String?> match(List<String> path) {
      final result = theme.match(_scope(path));
      return {
        'fontStyle': _fontStyleToString(result.fontStyle),
        if (result.foreground != 0) 'foreground': map[result.foreground],
        if (result.background != 0) 'background': map[result.background],
      };
    }

    test(
      'simpleMatch1',
      () => expect(match(['source']), {
        'background': '#100000',
        'fontStyle': 'not set',
      }),
    );
    test(
      'simpleMatch2',
      () => expect(match(['source.ts']), {
        'background': '#100000',
        'fontStyle': 'not set',
      }),
    );
    test(
      'simpleMatch3',
      () => expect(match(['source.tss']), {
        'background': '#100000',
        'fontStyle': 'not set',
      }),
    );
    test(
      'simpleMatch4',
      () => expect(match(['something']), {
        'background': '#100000',
        'fontStyle': 'not set',
      }),
    );
    test(
      'simpleMatch5',
      () => expect(match(['something.ts']), {
        'background': '#100000',
        'fontStyle': 'not set',
      }),
    );
    test(
      'simpleMatch6',
      () => expect(match(['something.tss']), {
        'background': '#100000',
        'fontStyle': 'not set',
      }),
    );
    test(
      'simpleMatch7',
      () => expect(match(['baz']), {
        'background': '#200000',
        'fontStyle': 'not set',
      }),
    );
    test(
      'simpleMatch8',
      () => expect(match(['baz.ts']), {
        'background': '#200000',
        'fontStyle': 'not set',
      }),
    );
    test(
      'simpleMatch9',
      () => expect(match(['baz.tss']), {
        'background': '#200000',
        'fontStyle': 'not set',
      }),
    );
    test(
      'simpleMatch10',
      () => expect(match(['constant']), {
        'foreground': '#300000',
        'fontStyle': 'italic',
      }),
    );
    test(
      'simpleMatch11',
      () => expect(match(['constant.string']), {
        'foreground': '#300000',
        'fontStyle': 'italic',
      }),
    );
    test(
      'simpleMatch12',
      () => expect(match(['constant.hex']), {
        'foreground': '#300000',
        'fontStyle': 'italic',
      }),
    );
    test(
      'simpleMatch13',
      () => expect(match(['constant.numeric']), {
        'foreground': '#400000',
        'fontStyle': 'italic',
      }),
    );
    test(
      'simpleMatch14',
      () => expect(match(['constant.numeric.baz']), {
        'foreground': '#400000',
        'fontStyle': 'italic',
      }),
    );
    test(
      'simpleMatch15',
      () => expect(match(['constant.numeric.hex']), {
        'foreground': '#400000',
        'fontStyle': 'bold',
      }),
    );
    test(
      'simpleMatch16',
      () => expect(match(['constant.numeric.hex.baz']), {
        'foreground': '#400000',
        'fontStyle': 'bold',
      }),
    );
    test(
      'simpleMatch17',
      () => expect(match(['constant.numeric.oct']), {
        'foreground': '#400000',
        'fontStyle': 'italic bold underline',
      }),
    );
    test(
      'simpleMatch18',
      () => expect(match(['constant.numeric.oct.baz']), {
        'foreground': '#400000',
        'fontStyle': 'italic bold underline',
      }),
    );
    test(
      'simpleMatch19',
      () => expect(match(['constant.numeric.dec']), {
        'foreground': '#500000',
        'fontStyle': 'none',
      }),
    );
    test(
      'simpleMatch20',
      () => expect(match(['constant.numeric.dec.baz']), {
        'foreground': '#500000',
        'fontStyle': 'none',
      }),
    );
    test(
      'simpleMatch21',
      () => expect(match(['storage.object.bar']), {
        'foreground': '#600000',
        'fontStyle': 'none',
      }),
    );
    test(
      'simpleMatch22',
      () => expect(match(['storage.object.bar.baz']), {
        'foreground': '#600000',
        'fontStyle': 'none',
      }),
    );
    test(
      'simpleMatch23',
      () => expect(match(['storage.object.bart']), {'fontStyle': 'not set'}),
    );
    test(
      'simpleMatch24',
      () => expect(match(['storage.object']), {'fontStyle': 'not set'}),
    );
    test(
      'simpleMatch25',
      () => expect(match(['storage']), {'fontStyle': 'not set'}),
    );

    test('defaultMatch1', () => expect(match(['']), {'fontStyle': 'not set'}));
    test(
      'defaultMatch2',
      () => expect(match(['bazz']), {'fontStyle': 'not set'}),
    );
    test(
      'defaultMatch3',
      () => expect(match(['asdfg']), {'fontStyle': 'not set'}),
    );

    test(
      'multiMatch1',
      () => expect(match(['bar']), {
        'background': '#200000',
        'fontStyle': 'not set',
      }),
    );
    test(
      'multiMatch2',
      () => expect(match(['source.css', 'selector', 'bar']), {
        'background': '#200000',
        'fontStyle': 'bold',
      }),
    );
  });

  test('Theme matching Microsoft/vscode#23460', () {
    final theme = _theme([
      {
        'settings': {'foreground': '#aec2e0', 'background': '#14191f'},
      },
      {
        'name': 'JSON String',
        'scope': 'meta.structure.dictionary.json string.quoted.double.json',
        'settings': {'foreground': '#FF410D'},
      },
      {
        'scope': 'meta.structure.dictionary.json string.quoted.double.json',
        'settings': {'foreground': '#ffffff'},
      },
      {
        'scope':
            'meta.structure.dictionary.value.json string.quoted.double.json',
        'settings': {'foreground': '#FF410D'},
      },
    ]);

    final path = _scope([
      'source.json',
      'meta.structure.dictionary.json',
      'meta.structure.dictionary.value.json',
      'string.quoted.double.json',
    ]);
    final result = theme.match(path);
    expect(theme.colorMap[result.foreground], '#FF410D');
  });

  test('Theme parsing can parse', () {
    final theme = const RawTheme({
      'settings': [
        {
          'settings': {'foreground': '#F8F8F2', 'background': '#272822'},
        },
        {
          'scope': 'source, something',
          'settings': {'background': '#100000'},
        },
        {
          'scope': ['bar', 'baz'],
          'settings': {'background': '#010000'},
        },
        {
          'scope': 'source.css selector bar',
          'settings': {'fontStyle': 'bold'},
        },
        {
          'scope': 'constant',
          'settings': {'fontStyle': 'italic', 'foreground': '#ff0000'},
        },
        {
          'scope': 'constant.numeric',
          'settings': {'foreground': '#00ff00'},
        },
        {
          'scope': 'constant.numeric.hex',
          'settings': {'fontStyle': 'bold'},
        },
        {
          'scope': 'constant.numeric.oct',
          'settings': {'fontStyle': 'bold italic underline'},
        },
        {
          'scope': 'constant.numeric.bin',
          'settings': {'fontStyle': 'bold strikethrough'},
        },
        {
          'scope': 'constant.numeric.dec',
          'settings': {'fontStyle': '', 'foreground': '#0000ff'},
        },
        {
          'scope': 'foo',
          'settings': {'fontStyle': '', 'foreground': '#CFA'},
        },
      ],
    });

    final expected = [
      const ThemeRule(
        '',
        null,
        0,
        foreground: '#F8F8F2',
        background: '#272822',
      ),
      const ThemeRule('source', null, 1, background: '#100000'),
      const ThemeRule('something', null, 1, background: '#100000'),
      const ThemeRule('bar', null, 2, background: '#010000'),
      const ThemeRule('baz', null, 2, background: '#010000'),
      const ThemeRule('bar', ['selector', 'source.css'], 3, fontStyle: .bold),
      const ThemeRule(
        'constant',
        null,
        4,
        fontStyle: .italic,
        foreground: '#ff0000',
      ),
      const ThemeRule('constant.numeric', null, 5, foreground: '#00ff00'),
      const ThemeRule('constant.numeric.hex', null, 6, fontStyle: .bold),
      ThemeRule(
        'constant.numeric.oct',
        null,
        7,
        fontStyle: FontStyle.bold | FontStyle.italic | FontStyle.underline,
      ),
      ThemeRule(
        'constant.numeric.bin',
        null,
        8,
        fontStyle: FontStyle.bold | FontStyle.strikethrough,
      ),
      const ThemeRule(
        'constant.numeric.dec',
        null,
        9,
        fontStyle: .none,
        foreground: '#0000ff',
      ),
      const ThemeRule('foo', null, 10, fontStyle: .none, foreground: '#CFA'),
    ];

    _expectRules(theme, expected);
  });

  test('Theme resolving strcmp works', () {
    final actual = ['bar', 'z', 'zu', 'a', 'ab', '']..sort();

    final expected = ['', 'a', 'ab', 'bar', 'z', 'zu'];
    expect(actual, expected);
  });

  test('Theme resolving strArrCmp works', () {
    void expectOrder(
      String testCase,
      List<String>? a,
      List<String>? b,
      int expected,
    ) => expect(compareNames(a, b), expected, reason: testCase);

    expectOrder('001', null, null, 0);
    expectOrder('002', null, [], -1);
    expectOrder('003', null, ['a'], -1);
    expectOrder('004', [], null, 1);
    expectOrder('005', ['a'], null, 1);
    expectOrder('006', [], [], 0);
    expectOrder('007', [], ['a'], -1);
    expectOrder('008', ['a'], [], 1);
    expectOrder('009', ['a'], ['a'], 0);
    expectOrder('010', ['a', 'b'], ['a'], 1);
    expectOrder('011', ['a'], ['a', 'b'], -1);
    expectOrder('012', ['a', 'b'], ['a', 'b'], 0);
    expectOrder('013', ['a', 'b'], ['a', 'c'], -1);
    expectOrder('014', ['a', 'c'], ['a', 'b'], 1);
  });

  test('Theme resolving always has defaults', () {
    final actual = TokenTheme.of([]);
    final colorMap = ColorMap();
    final a = colorMap.idOf('#000000');
    final b = colorMap.idOf('#ffffff');
    _expectTheme(
      actual,
      colorMap,
      StyleAttributes(fontStyle: .none, foreground: a, background: b),
      ThemeNode(const NodeRule(0, [], StyleAttributes())),
    );
  });

  test('Theme resolving respects incoming defaults 1', () {
    final actual = TokenTheme.of([const ThemeRule('', null, -1)]);
    final colorMap = ColorMap();
    final a = colorMap.idOf('#000000');
    final b = colorMap.idOf('#ffffff');
    _expectTheme(
      actual,
      colorMap,
      StyleAttributes(fontStyle: .none, foreground: a, background: b),
      ThemeNode(const NodeRule(0, [], StyleAttributes())),
    );
  });

  test('Theme resolving respects incoming defaults 2', () {
    final actual = TokenTheme.of([
      const ThemeRule('', null, -1, fontStyle: .none),
    ]);
    final colorMap = ColorMap();
    final a = colorMap.idOf('#000000');
    final b = colorMap.idOf('#ffffff');
    _expectTheme(
      actual,
      colorMap,
      StyleAttributes(fontStyle: .none, foreground: a, background: b),
      ThemeNode(const NodeRule(0, [], StyleAttributes())),
    );
  });

  test('Theme resolving respects incoming defaults 3', () {
    final actual = TokenTheme.of([
      const ThemeRule('', null, -1, fontStyle: .bold),
    ]);
    final colorMap = ColorMap();
    final a = colorMap.idOf('#000000');
    final b = colorMap.idOf('#ffffff');
    _expectTheme(
      actual,
      colorMap,
      StyleAttributes(fontStyle: .bold, foreground: a, background: b),
      ThemeNode(const NodeRule(0, [], StyleAttributes())),
    );
  });

  test('Theme resolving respects incoming defaults 4', () {
    final actual = TokenTheme.of([
      const ThemeRule('', null, -1, foreground: '#ff0000'),
    ]);
    final colorMap = ColorMap();
    final a = colorMap.idOf('#ff0000');
    final b = colorMap.idOf('#ffffff');
    _expectTheme(
      actual,
      colorMap,
      StyleAttributes(fontStyle: .none, foreground: a, background: b),
      ThemeNode(const NodeRule(0, [], StyleAttributes())),
    );
  });

  test('Theme resolving respects incoming defaults 5', () {
    final actual = TokenTheme.of([
      const ThemeRule('', null, -1, background: '#ff0000'),
    ]);
    final colorMap = ColorMap();
    final a = colorMap.idOf('#000000');
    final b = colorMap.idOf('#ff0000');
    _expectTheme(
      actual,
      colorMap,
      StyleAttributes(fontStyle: .none, foreground: a, background: b),
      ThemeNode(const NodeRule(0, [], StyleAttributes())),
    );
  });

  test('Theme resolving can merge incoming defaults', () {
    final actual = TokenTheme.of([
      const ThemeRule('', null, -1, background: '#ff0000'),
      const ThemeRule('', null, -1, foreground: '#00ff00'),
      const ThemeRule('', null, -1, fontStyle: .bold),
    ]);
    final colorMap = ColorMap();
    final a = colorMap.idOf('#00ff00');
    final b = colorMap.idOf('#ff0000');
    _expectTheme(
      actual,
      colorMap,
      StyleAttributes(fontStyle: .bold, foreground: a, background: b),
      ThemeNode(const NodeRule(0, [], StyleAttributes())),
    );
  });

  test('Theme resolving defaults are inherited', () {
    final actual = TokenTheme.of([
      const ThemeRule(
        '',
        null,
        -1,
        foreground: '#F8F8F2',
        background: '#272822',
      ),
      const ThemeRule('var', null, -1, foreground: '#ff0000'),
    ]);
    final colorMap = ColorMap();
    final a = colorMap.idOf('#F8F8F2');
    final b = colorMap.idOf('#272822');
    final c = colorMap.idOf('#ff0000');
    _expectTheme(
      actual,
      colorMap,
      StyleAttributes(fontStyle: .none, foreground: a, background: b),
      ThemeNode(const NodeRule(0, [], StyleAttributes()), [], {
        'var': ThemeNode(NodeRule(1, const [], StyleAttributes(foreground: c))),
      }),
    );
  });

  test('Theme resolving same rules get merged', () {
    final actual = TokenTheme.of([
      const ThemeRule(
        '',
        null,
        -1,
        foreground: '#F8F8F2',
        background: '#272822',
      ),
      const ThemeRule('var', null, 1, fontStyle: .bold),
      const ThemeRule('var', null, 0, foreground: '#ff0000'),
    ]);
    final colorMap = ColorMap();
    final a = colorMap.idOf('#F8F8F2');
    final b = colorMap.idOf('#272822');
    final c = colorMap.idOf('#ff0000');
    _expectTheme(
      actual,
      colorMap,
      StyleAttributes(fontStyle: .none, foreground: a, background: b),
      ThemeNode(const NodeRule(0, [], StyleAttributes()), [], {
        'var': ThemeNode(
          NodeRule(
            1,
            const [],
            StyleAttributes(fontStyle: .bold, foreground: c),
          ),
        ),
      }),
    );
  });

  test('Theme resolving rules are inherited 1', () {
    final actual = TokenTheme.of([
      const ThemeRule(
        '',
        null,
        -1,
        foreground: '#F8F8F2',
        background: '#272822',
      ),
      const ThemeRule('var', null, -1, fontStyle: .bold, foreground: '#ff0000'),
      const ThemeRule('var.identifier', null, -1, foreground: '#00ff00'),
    ]);
    final colorMap = ColorMap();
    final a = colorMap.idOf('#F8F8F2');
    final b = colorMap.idOf('#272822');
    final c = colorMap.idOf('#ff0000');
    final d = colorMap.idOf('#00ff00');
    _expectTheme(
      actual,
      colorMap,
      StyleAttributes(fontStyle: .none, foreground: a, background: b),
      ThemeNode(const NodeRule(0, [], StyleAttributes()), [], {
        'var': ThemeNode(
          NodeRule(
            1,
            const [],
            StyleAttributes(fontStyle: .bold, foreground: c),
          ),
          [],
          {
            'identifier': ThemeNode(
              NodeRule(
                2,
                const [],
                StyleAttributes(fontStyle: .bold, foreground: d),
              ),
            ),
          },
        ),
      }),
    );
  });

  test('Theme resolving rules are inherited 2', () {
    final actual = TokenTheme.of([
      const ThemeRule(
        '',
        null,
        -1,
        foreground: '#F8F8F2',
        background: '#272822',
      ),
      const ThemeRule('var', null, -1, fontStyle: .bold, foreground: '#ff0000'),
      const ThemeRule('var.identifier', null, -1, foreground: '#00ff00'),
      const ThemeRule(
        'constant',
        null,
        4,
        fontStyle: .italic,
        foreground: '#100000',
      ),
      const ThemeRule('constant.numeric', null, 5, foreground: '#200000'),
      const ThemeRule('constant.numeric.hex', null, 6, fontStyle: .bold),
      ThemeRule(
        'constant.numeric.oct',
        null,
        7,
        fontStyle: FontStyle.bold | FontStyle.italic | FontStyle.underline,
      ),
      const ThemeRule(
        'constant.numeric.dec',
        null,
        8,
        fontStyle: .none,
        foreground: '#300000',
      ),
    ]);
    final colorMap = ColorMap();
    final a = colorMap.idOf('#F8F8F2');
    final b = colorMap.idOf('#272822');
    final c = colorMap.idOf('#100000');
    final d = colorMap.idOf('#200000');
    final e = colorMap.idOf('#300000');
    final f = colorMap.idOf('#ff0000');
    final g = colorMap.idOf('#00ff00');
    _expectTheme(
      actual,
      colorMap,
      StyleAttributes(fontStyle: .none, foreground: a, background: b),
      ThemeNode(const NodeRule(0, [], StyleAttributes()), [], {
        'var': ThemeNode(
          NodeRule(
            1,
            const [],
            StyleAttributes(fontStyle: .bold, foreground: f),
          ),
          [],
          {
            'identifier': ThemeNode(
              NodeRule(
                2,
                const [],
                StyleAttributes(fontStyle: .bold, foreground: g),
              ),
            ),
          },
        ),
        'constant': ThemeNode(
          NodeRule(
            1,
            const [],
            StyleAttributes(fontStyle: .italic, foreground: c),
          ),
          [],
          {
            'numeric': ThemeNode(
              NodeRule(
                2,
                const [],
                StyleAttributes(fontStyle: .italic, foreground: d),
              ),
              [],
              {
                'hex': ThemeNode(
                  NodeRule(
                    3,
                    const [],
                    StyleAttributes(fontStyle: .bold, foreground: d),
                  ),
                ),
                'oct': ThemeNode(
                  NodeRule(
                    3,
                    const [],
                    StyleAttributes(
                      fontStyle:
                          FontStyle.bold |
                          FontStyle.italic |
                          FontStyle.underline,
                      foreground: d,
                    ),
                  ),
                ),
                'dec': ThemeNode(
                  NodeRule(
                    3,
                    const [],
                    StyleAttributes(fontStyle: .none, foreground: e),
                  ),
                ),
              },
            ),
          },
        ),
      }),
    );
  });

  test('Theme resolving rules with parent scopes', () {
    final actual = TokenTheme.of([
      const ThemeRule(
        '',
        null,
        -1,
        foreground: '#F8F8F2',
        background: '#272822',
      ),
      const ThemeRule('var', null, -1, fontStyle: .bold, foreground: '#100000'),
      const ThemeRule('var.identifier', null, -1, foreground: '#200000'),
      const ThemeRule(
        'var',
        ['source.css'],
        1,
        fontStyle: .italic,
        foreground: '#300000',
      ),
      const ThemeRule('var', ['source.css'], 2, fontStyle: .underline),
    ]);
    final colorMap = ColorMap();
    final a = colorMap.idOf('#F8F8F2');
    final b = colorMap.idOf('#272822');
    final c = colorMap.idOf('#100000');
    final d = colorMap.idOf('#300000');
    final e = colorMap.idOf('#200000');
    _expectTheme(
      actual,
      colorMap,
      StyleAttributes(fontStyle: .none, foreground: a, background: b),
      ThemeNode(const NodeRule(0, [], StyleAttributes()), [], {
        'var': ThemeNode(
          NodeRule(
            1,
            const [],
            StyleAttributes(fontStyle: .bold, foreground: c),
          ),
          [
            NodeRule(1, [
              'source.css',
            ], StyleAttributes(fontStyle: .underline, foreground: d)),
          ],
          {
            'identifier': ThemeNode(
              NodeRule(
                2,
                const [],
                StyleAttributes(fontStyle: .bold, foreground: e),
              ),
              [
                NodeRule(1, [
                  'source.css',
                ], StyleAttributes(fontStyle: .underline, foreground: d)),
              ],
            ),
          },
        ),
      }),
    );
  });

  test('Theme resolving a rule with child combinator', () {
    final theme = _theme([
      {
        'settings': {'foreground': '#100000'},
      },
      {
        'scope': 'b a',
        'settings': {'foreground': '#200000'},
      },
      {
        'scope': 'b > a',
        'settings': {'foreground': '#300000'},
      },
      {
        'scope': 'c > b > a',
        'settings': {'foreground': '#400000'},
      },
      {
        'scope': 'a',
        'settings': {'foreground': '#500000'},
      },
    ]);

    final colorMap = theme.colorMap;
    String? match(List<String> path) {
      final result = theme.match(_scope(path));
      return colorMap[result.foreground];
    }

    expect(match(['b', 'a']), '#300000', reason: 'b a');
    expect(match(['b', 'c', 'a']), '#200000', reason: 'b c a');
    expect(match(['c', 'b', 'a']), '#400000', reason: 'c b a');
    expect(match(['c', 'b', 'd', 'a']), '#200000', reason: 'c b d a');
  });

  test(
    'Theme resolving should give deeper scopes higher specificity (#233)',
    () {
      final theme = _theme([
        {
          'settings': {'foreground': '#100000'},
        },
        {
          'scope': 'y.z a.b',
          'settings': {'foreground': '#200000'},
        },
        {
          'scope': 'x y a.b',
          'settings': {'foreground': '#300000'},
        },
      ]);

      final colorMap = theme.colorMap;

      String? match(List<String> path) {
        final result = theme.match(_scope(path));
        return colorMap[result.foreground];
      }

      // Sanity check
      expect(match(['x', 'a.b']), null, reason: 'x a.b');
      expect(match(['y', 'a.b']), null, reason: 'y a.b');
      expect(match(['y.z', 'a']), null, reason: 'y.z a');
      expect(match(['x', 'y', 'a.b']), '#300000', reason: 'x y a.b');

      // Even though the 'x y a.b' rule has more scopes in its path, the 'y.z a.b' rule has
      // a deeper match, so it should take precedence.
      expect(match(['x', 'y.z', 'a.b']), '#200000', reason: 'y.z a.b');
    },
  );

  test('Theme resolving issue #38: ignores rules with invalid colors', () {
    final theme = const RawTheme({
      'settings': [
        {
          'settings': {'background': '#222222', 'foreground': '#cccccc'},
        },
        {
          'name': 'Variable',
          'scope': 'variable',
          'settings': {'fontStyle': ''},
        },
        {
          'name': 'Function argument',
          'scope': 'variable.parameter',
          'settings': {'fontStyle': 'italic', 'foreground': ''},
        },
        {
          'name': 'Library variable',
          'scope': 'support.other.variable',
          'settings': {'fontStyle': ''},
        },
        {
          'name': 'Function argument',
          'scope': 'variable.other',
          'settings': {'foreground': '', 'fontStyle': 'normal'},
        },
        {
          'name': 'Coffeescript Function argument',
          'scope': 'variable.parameter.function.coffee',
          'settings': {'foreground': '#F9D423', 'fontStyle': 'italic'},
        },
      ],
    });

    final expected = [
      const ThemeRule(
        '',
        null,
        0,
        foreground: '#cccccc',
        background: '#222222',
      ),
      const ThemeRule('variable', null, 1, fontStyle: .none),
      const ThemeRule('variable.parameter', null, 2, fontStyle: .italic),
      const ThemeRule('support.other.variable', null, 3, fontStyle: .none),
      const ThemeRule('variable.other', null, 4, fontStyle: .none),
      const ThemeRule(
        'variable.parameter.function.coffee',
        null,
        5,
        fontStyle: .italic,
        foreground: '#F9D423',
      ),
    ];

    _expectRules(theme, expected);
  });

  test(
    'Theme resolving issue #35: Trailing comma in a tmTheme scope selector',
    () {
      final theme = RawTheme({
        'settings': [
          {
            'settings': {'background': '#25292C', 'foreground': '#EFEFEF'},
          },
          {
            'name': 'CSS at-rule keyword control',
            'scope': [
              'meta.at-rule.return.scss,',
              'meta.at-rule.return.scss punctuation.definition,',
              'meta.at-rule.else.scss,',
              'meta.at-rule.else.scss punctuation.definition,',
              'meta.at-rule.if.scss,',
              'meta.at-rule.if.scss punctuation.definition,',
            ].join('\n'),
            'settings': {'foreground': '#CC7832'},
          },
        ],
      });

      final expected = [
        const ThemeRule(
          '',
          null,
          0,
          foreground: '#EFEFEF',
          background: '#25292C',
        ),
        const ThemeRule(
          'meta.at-rule.return.scss',
          null,
          1,
          foreground: '#CC7832',
        ),
        const ThemeRule(
          'punctuation.definition',
          ['meta.at-rule.return.scss'],
          1,
          foreground: '#CC7832',
        ),
        const ThemeRule(
          'meta.at-rule.else.scss',
          null,
          1,
          foreground: '#CC7832',
        ),
        const ThemeRule(
          'punctuation.definition',
          ['meta.at-rule.else.scss'],
          1,
          foreground: '#CC7832',
        ),
        const ThemeRule('meta.at-rule.if.scss', null, 1, foreground: '#CC7832'),
        const ThemeRule(
          'punctuation.definition',
          ['meta.at-rule.if.scss'],
          1,
          foreground: '#CC7832',
        ),
      ];

      _expectRules(theme, expected);
    },
  );
}
