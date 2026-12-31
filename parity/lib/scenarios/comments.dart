import 'package:donaco/donaco.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import 'indentation.dart' show TwoLanguages, TwoLanguagesTokenizer;
import 'lines_operations.dart' show LinesEditor;

/// What the languages have. `parity/upstream/comments.ts` has the same.
const commentRules = <CommentRule?>[
  // As JavaScript, CSS, HTML, Python and Batch
  CommentRule(
    lineComment: LineCommentConfig(comment: '//'),
    blockComment: (open: '/*', close: '*/'),
  ),
  CommentRule(blockComment: (open: '/*', close: '*/')),
  CommentRule(blockComment: (open: '<!--', close: '-->')),
  CommentRule(
    lineComment: LineCommentConfig(comment: '#'),
    blockComment: (open: '"""', close: '"""'),
  ),
  CommentRule(lineComment: LineCommentConfig(comment: '@Rem ', noIndent: true)),
  // In the first column, but with block comments, and in letters
  CommentRule(
    lineComment: LineCommentConfig(comment: '//', noIndent: true),
    blockComment: (open: '{/*', close: '*/}'),
  ),
  CommentRule(lineComment: LineCommentConfig(comment: 'rem')),
  CommentRule(),
  null,
  // As ini files
  CommentRule(
    lineComment: LineCommentConfig(comment: ';'),
    blockComment: (open: ';', close: ' '),
  ),
];

/// Covers `contrib/comment`: runs the commands one after the other in a view model,
/// with several cursors, in a text with two languages.
///
/// `parity/upstream/comments.ts` runs upstream's own actions.
class CommentsScenario extends Scenario {
  const CommentsScenario();

  @override
  String get name => 'comments';

  static const _indents = ['', '', ' ', '  ', '    ', '\t', '\t ', '  \t'];
  static const _texts = [
    ...['x', 'a b', 'foo();', '', ' ', '  ', 'Việt 😀', '<x', '> y', '"'],
    ...['/', '*', '-', '#', 'REM x', 'remark'],
  ];

  static String _line(Rng rng, List<CommentRule?> rules) {
    String maybe(String? token) => token == null || rng.below(3) == 0
        ? ''
        : rng.below(2) == 0
        ? token.trimRight()
        : rng.below(8) == 0
        ? token.toUpperCase()
        : token;
    String text() => _texts[rng.below(_texts.length)];
    String space() => ['', ' ', ' ', '  '][rng.below(4)];
    final rule = rules[rng.below(rules.length)];
    final line = maybe(rule?.lineComment?.comment);
    final (:open, :close) = rule?.blockComment ?? (open: null, close: null);
    return switch (rng.below(6)) {
      0 || 1 => text(),
      2 => line + space() + text(),
      3 => maybe(open) + space() + text() + space() + maybe(close),
      4 =>
        text() +
            maybe(open) +
            space() +
            text() +
            space() +
            maybe(close) +
            space() +
            text(),
      _ =>
        maybe(open) +
            text() +
            maybe(close) +
            space() +
            maybe(open) +
            text() +
            maybe(close),
    };
  }

  @override
  Object? generate(Rng rng) {
    T pick<T>(List<T> list) => list[rng.below(list.length)];
    final languages = [
      for (var i = 0; i < 2; i++) rng.below(commentRules.length),
    ];
    final rules = [for (final index in languages) commentRules[index]];
    var indent = pick(_indents);
    return {
      'lines': [
        for (var i = 1 + rng.below(7); i > 0; i--)
          (rng.below(3) == 0 ? indent = pick(_indents) : indent) +
              (rng.below(6) == 0 ? '' : _line(rng, rules)),
      ],
      'languages': languages,
      'tabSize': 1 + rng.below(8),
      'indentSize': 1 + rng.below(8),
      'options': {
        if (rng.below(2) == 0)
          'comments': {
            if (rng.below(2) == 0) 'insertSpace': rng.below(4) == 0,
            if (rng.below(2) == 0) 'ignoreEmptyLines': rng.below(4) == 0,
          },
        if (rng.below(8) == 0) 'multiCursorMergeOverlapping': false,
        if (rng.below(16) == 0) 'readOnly': true,
      },
      // The rest has the language of the text.
      'tokenized': rng.below(8),
      'steps': [
        for (var i = 1 + rng.below(4); i > 0; i--) ...[
          if (rng.below(4) > 0) ['select', _selections(rng)],
          [pick(CommentCommands.all).id, null],
          if (rng.below(8) == 0)
            [
              'type',
              pick(const ['x', ' ']),
            ],
          if (rng.below(4) == 0) ...[
            ['undo', null],
            if (rng.below(2) == 0) ['redo', null],
          ],
        ],
      ],
    };
  }

  /// The place of the start of each selection, and the lines to its end, which is
  /// often the start of a line or before the start of the selection.
  static List<List<int>> _selections(Rng rng) => [
    for (var i = 1 + rng.below(rng.below(3) == 0 ? 5 : 2); i > 0; i--)
      switch ((rng.below(8), rng.below(3) == 0 ? 0 : rng.below(40))) {
        (final line, final column) when rng.below(2) == 0 => [
          line,
          column,
          0,
          column,
        ],
        (final line, final column) => [
          line,
          column,
          rng.below(4),
          rng.below(3) == 0 ? 0 : rng.below(40),
        ],
      },
  ];

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final service = TwoLanguages([
      for (final index in input['languages']! as List<Object?>)
        LanguageConfiguration(comments: commentRules[index! as int]),
    ]);
    final registration = tokenizationRegistry.register(
      TwoLanguages.names.first,
      const TwoLanguagesTokenizer(),
    );
    final model = createModel(
      (input['lines']! as List<Object?>).join('\n'),
      service,
      tabSize: input['tabSize']! as int,
      indentSize: input['indentSize']! as int,
      languages: TwoLanguages.names,
    );
    final viewModel = createViewContext(
      model,
      input['options']! as Map<String, Object?>,
      service,
    ).viewModel;
    final previousHandler = errorHandler.unexpectedErrorHandler;
    final errors = <String>[];
    errorHandler.unexpectedErrorHandler = (_, _) => errors.add('unexpected');
    try {
      if (input['tokenized']! as int case final line && > 0) {
        model.tokenization.forceTokenization(1 + line % model.lineCount);
      }
      final editor = LinesEditor(
        model,
        viewModel,
        commands: CommentCommands.all,
      );
      final results = [
        for (final step in (input['steps']! as List).cast<List<Object?>>())
          editor.run(step),
      ];
      // How often depends on how often somebody asks for the tokens.
      return [results, errors.isNotEmpty];
    } finally {
      viewModel.dispose();
      model.dispose();
      errorHandler.unexpectedErrorHandler = previousHandler;
      registration.dispose();
    }
  }
}
