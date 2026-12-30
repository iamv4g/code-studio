import 'dart:async';

import 'package:avide_textmate/avide_textmate.dart';
import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

/// A small language, written for the tests. `<calc>` begins another one in it.
const kToy = '''
{
  "scopeName": "source.toy",
  "patterns": [
    {"include": "#comment"},
    {"include": "#string"},
    {"match": "\\\\b(if|end)\\\\b", "name": "keyword.toy"},
    {"begin": "<calc>", "end": "</calc>", "contentName": "meta.embedded.calc",
     "patterns": [{"include": "source.calc"}]}
  ],
  "repository": {
    "comment": {
      "patterns": [
        {"match": "#.*", "name": "comment.line.toy"},
        {"begin": "/\\\\*", "end": "\\\\*/", "name": "comment.block.toy"}
      ]
    },
    "string": {
      "begin": "\\"", "end": "\\"", "name": "string.quoted.toy",
      "patterns": [{"match": "\\\\{[^}]*\\\\}", "name": "meta.template.toy"}]
    }
  }
}
''';

const kCalc = r'''
{
  "scopeName": "source.calc",
  "patterns": [{"match": "\\d+", "name": "constant.numeric.calc"}]
}
''';

const kGrammars = {'source.toy': kToy, 'source.calc': kCalc};

const kToyLanguage = TextMateLanguage(
  'toy',
  scopeName: 'source.toy',
  embeddedLanguages: {'meta.embedded.calc': 'calc'},
);

EditorColor color(String hex) => .fromHex(hex);

TextMateTheme themeOf(List<Object?> rules) => TextMateTheme(
  [
    {'tokenColors': rules},
  ],
  foreground: color('#111111'),
  background: color('#eeeeee'),
);

final dark = themeOf([
  {
    'scope': 'comment',
    'settings': {'foreground': '#00ff00', 'fontStyle': 'italic'},
  },
  {
    'scope': 'string',
    'settings': {'foreground': '#ff0000'},
  },
  {
    'scope': 'keyword',
    'settings': {'foreground': '#0000ff', 'fontStyle': 'bold'},
  },
  {
    'scope': 'constant.numeric',
    'settings': {'foreground': '#ff00ff'},
  },
]);

class const _Theme() implements IColorTheme, IThemeService {
  @override
  EditorColorScheme get type => .dark;
  @override
  EditorColor? getColor(ThemeColor color, {bool useDefault = true}) => null;
  @override
  bool defines(ThemeColor color) => false;
  @override
  IColorTheme get colorTheme => this;
  @override
  Event<IColorTheme> get onDidColorThemeChange => .none;
}

class const _Clipboard() implements IEditorClipboard {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// What an application has, for one test. It knows the languages `toy` and `calc`.
EditorServices createServices() {
  final fonts = FontMeasurements((_, requests) => .filled(requests.length, 10));
  final services = EditorServices(
    fontMeasurements: fonts,
    themes: const _Theme(),
    scheduleAtNextAnimationFrame: (_) => Disposable.none,
    clipboard: const _Clipboard(),
  );
  final languages = [
    for (final id in ['toy', 'calc'])
      services.languages.registerLanguage(LanguageExtensionPoint(id: id)),
  ];
  addTearDown(() {
    for (final language in languages) {
      language.dispose();
    }
    services.dispose();
    fonts.dispose();
  });
  return services;
}

/// Waits until everything that can go on has done so.
Future<void> settle() => Future.delayed(Duration.zero);

extension Colors on ITextModel {
  /// The parts of a line with their colors, such as `if #0000ff bold, x #111111`.
  ///
  /// It asks for the tokens that are there, or with [isForced] for right ones.
  String colorsOf(int line, {bool isForced = true}) {
    if (isForced) tokenization.forceTokenization(line);
    final tokens = tokenization.getLineTokens(line);
    return [
      for (var i = 0; i < tokens.count; i++)
        [
          tokens.getTokenText(i),
          ?tokenizationRegistry.colorMap
              ?.elementAtOrNull(tokens.getForeground(i).value)
              ?.formatHex(),
          if (tokens.getPresentation(i).italic) 'italic',
          if (tokens.getPresentation(i).bold) 'bold',
        ].join(' '),
    ].join(', ');
  }

  /// What the tokens of a line are for the editor, and in which language.
  String typesOf(int line) {
    tokenization.forceTokenization(line);
    final tokens = tokenization.getLineTokens(line);
    return [
      for (var i = 0; i < tokens.count; i++)
        '${tokens.getTokenText(i)} ${tokens.getStandardTokenType(i).name} '
            '${tokens.getLanguageId(i)}',
    ].join(', ');
  }

  void replace(Range range, String text) =>
      pushEditOperations(null, [.replace(range, text)], null);
}
