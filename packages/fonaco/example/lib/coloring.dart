import 'package:avide_textmate/avide_textmate.dart';
import 'package:donaco/donaco.dart';

/// Colors the code of the example.
///
/// The grammars and the colors are written for it and know only a little of their
/// languages. A real application reads those that it has from files.
TextMateColoring createColoring(EditorServices services) {
  for (final (id, name, lineComment) in [
    ('dart', 'Dart', '//'),
    ('sql', 'SQL', '--'),
  ]) {
    services
      ..languages.registerLanguage(
        LanguageExtensionPoint(id: id, aliases: [name], extensions: ['.$id']),
      )
      ..languageConfigurations.register(
        id,
        LanguageConfiguration(
          comments: CommentRule(
            lineComment: LineCommentConfig(comment: lineComment),
          ),
          brackets: const [
            (open: '(', close: ')'),
            (open: '[', close: ']'),
            (open: '{', close: '}'),
          ],
        ),
      );
  }
  return TextMateColoring(
      languages: services.languages,
      readGrammar: (scopeName) async => _kGrammars[scopeName],
      theme: codeColorsOf(services.themes.colorTheme),
    )
    ..add(
      const TextMateLanguage(
        'dart',
        scopeName: 'source.dart',
        // What stands in `sql('''…''')`.
        embeddedLanguages: {'meta.embedded.sql': 'sql'},
      ),
    )
    ..add(const TextMateLanguage('sql', scopeName: 'source.sql'));
}

/// The colors of code that go with [theme].
TextMateTheme codeColorsOf(IColorTheme theme) => TextMateTheme(
  [theme.type == .dark ? _dark : _light],
  foreground: theme.getColor(kEditorForeground)!,
  background: theme.getColor(kEditorBackground)!,
);

final _dark = _rules(
  comment: '#7F9F7F',
  string: '#E0A890',
  escape: '#F0D080',
  keyword: '#88B8F0',
  type: '#70D0C0',
  function: '#E8E0A0',
  number: '#C0B0F0',
);

final _light = _rules(
  comment: '#4F7F4F',
  string: '#A04028',
  escape: '#906000',
  keyword: '#1050C0',
  type: '#107880',
  function: '#705010',
  number: '#7030A0',
);

Map<String, Object?> _rules({
  required String comment,
  required String string,
  required String escape,
  required String keyword,
  required String type,
  required String function,
  required String number,
}) => {
  'tokenColors': [
    for (final (scope, color, style) in [
      ('comment', comment, 'italic'),
      ('string', string, ''),
      ('constant.character.escape, variable.interpolated', escape, ''),
      ('keyword', keyword, ''),
      ('entity.name.type', type, ''),
      ('entity.name.function', function, ''),
      ('constant.numeric, constant.language', number, ''),
      ('meta.embedded keyword', keyword, 'bold'),
    ])
      {
        'scope': scope,
        'settings': {'foreground': color, 'fontStyle': style},
      },
  ],
};

const _kGrammars = {
  'source.dart': r"""
{
  "scopeName": "source.dart",
  "patterns": [{"include": "#code"}],
  "repository": {
    "code": {
      "patterns": [
        {"match": "//.*", "name": "comment.line.dart"},
        {"begin": "/\\*", "end": "\\*/", "name": "comment.block.dart"},
        {"include": "#sql"},
        {"include": "#string"},
        {"match": "\\b(?:true|false|null|this|super)\\b", "name": "constant.language.dart"},
        {"match": "\\b(?:import|export|library|part|class|enum|extension|mixin|typedef|extends|implements|with|abstract|sealed|static|final|const|late|var|void|required|if|else|for|in|while|do|switch|case|default|break|continue|return|throw|try|catch|finally|on|async|await|yield|new|is|as|get|set)\\b", "name": "keyword.dart"},
        {"match": "\\b(?:0x\\h+|\\d+(?:\\.\\d+)?(?:e[+-]?\\d+)?)\\b", "name": "constant.numeric.dart"},
        {"match": "\\b_?[A-Z]\\w*|\\b(?:int|double|num|bool)\\b", "name": "entity.name.type.dart"},
        {"match": "\\b[a-z_$][\\w$]*(?=\\()", "name": "entity.name.function.dart"},
        {"begin": "\\{", "end": "\\}", "patterns": [{"include": "#code"}]}
      ]
    },
    "sql": {
      "begin": "\\b(sql)\\s*\\(\\s*(''')",
      "beginCaptures": {
        "1": {"name": "entity.name.function.dart"},
        "2": {"name": "string.begin.dart"}
      },
      "end": "'''",
      "endCaptures": {"0": {"name": "string.end.dart"}},
      "contentName": "meta.embedded.sql",
      "patterns": [{"include": "source.sql"}]
    },
    "string": {
      "patterns": [
        {"begin": "'''", "end": "'''", "name": "string.quoted.triple.dart", "patterns": [{"include": "#inString"}]},
        {"begin": "'", "end": "'|$", "name": "string.quoted.single.dart", "patterns": [{"include": "#inString"}]}
      ]
    },
    "inString": {
      "patterns": [
        {"match": "\\\\.", "name": "constant.character.escape.dart"},
        {"match": "\\$[A-Za-z_]\\w*", "name": "variable.interpolated.dart"},
        {
          "begin": "\\$\\{",
          "end": "\\}",
          "name": "variable.interpolated.dart",
          "contentName": "meta.embedded.dart",
          "patterns": [{"include": "#code"}]
        }
      ]
    }
  }
}
""",
  'source.sql': r"""
{
  "scopeName": "source.sql",
  "patterns": [
    {"match": "--.*", "name": "comment.line.sql"},
    {"begin": "'(?!'')", "end": "'", "name": "string.quoted.sql"},
    {"match": "(?i)\\b(?:select|from|where|join|on|group|order|by|having|limit|as|and|or|not|in|insert|into|values|update|set|delete|desc|asc)\\b", "name": "keyword.sql"},
    {"match": "\\b\\d+\\b", "name": "constant.numeric.sql"},
    {"match": "\\b\\w+(?=\\()", "name": "entity.name.function.sql"}
  ]
}
""",
};
