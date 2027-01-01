import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/snippet/browser/snippet_session.dart';

import '../scenario.dart';
import 'code_editor.dart' show createEditorServices, editorTextOptions;

/// Covers `contrib/snippet` in an editor: snippets at several cursors and inside of each
/// other, their variables, and what the user does in them.
///
/// `parity/upstream/snippetSession.ts` corrects what `port/notes/snippet.md` explains, and
/// says which. What upstream gets wrong in a way that is not easily corrected there is not
/// in the input: a placeholder that has its text from a later edit, and one with a
/// smaller number inside of another one.
class SnippetSessionScenario extends Scenario {
  const SnippetSessionScenario();

  @override
  String get name => 'snippetSession';

  static const _texts = [
    ...['a', 'foo', 'Bar', ' ', '  ', '\t', '\n', '\n\t', '\n  ', '-', '😀'],
  ];
  static const _variables = [
    ...['TM_SELECTED_TEXT', 'SELECTION', 'TM_CURRENT_LINE', 'TM_CURRENT_WORD'],
    ...['TM_LINE_INDEX', 'TM_LINE_NUMBER', 'CURSOR_INDEX', 'CURSOR_NUMBER'],
    ...['CLIPBOARD', 'TM_FILENAME', 'TM_FILENAME_BASE', 'TM_DIRECTORY', 'FOO'],
    ...['TM_DIRECTORY_BASE', 'TM_FILEPATH', 'RELATIVE_FILEPATH'],
    ...['WORKSPACE_NAME', 'LINE_COMMENT'],
  ];
  static const _transforms = [
    ...[r'/(.*)/$1$1/', '/a/b/', r'/(\w+)/${1:/upcase}/g', '/^/\n\t/', '/x//'],
    ...[
      r'/(.+)/${1:?y:n}/',
      '/o/\n/g',
      r'/(a)?(x)?/${1:+\n }${2:-z}/',
      '/ /  /g',
    ],
  ];

  /// A snippet. Numbers inside of a placeholder are larger than its own.
  static String template(
    Rng rng,
    int depth,
    int first, {
    bool isOneLine = false,
  }) {
    T pick<T>(List<T> list) => list[rng.below(list.length)];
    String text(int max) => [
      for (var i = rng.below(max); i > 0; i--)
        switch (pick(_texts)) {
          final text when isOneLine && text.startsWith('\n') => '.',
          final text => text,
        },
    ].join();
    final result = StringBuffer();
    for (var i = rng.below(depth == 2 ? 5 : 3); i >= 0; i--) {
      // With 9 and more upstream mixes them up when one snippet goes into another.
      final index = first + rng.below(depth == 2 ? 3 : 2);
      result.write(switch (rng.below(14)) {
        0 || 1 || 2 => text(4),
        3 || 4 => '\$$index',
        5 => '\${$index|a,${text(2)}b,c|}',
        6 || 7 => '\${$index${pick(_transforms)}}',
        8 || 9 || 10 when depth > 0 =>
          '\${$index:${text(2)}'
              '${template(rng, depth - 1, index + 1, isOneLine: isOneLine)}}',
        8 || 9 || 10 => '\${$index:${text(3)}}',
        11 => depth == 2 ? r'$0' : 'z',
        12 => '\${${pick(_variables)}${pick(_transforms)}}',
        _ => '\${${pick(_variables)}${rng.below(2) == 0 ? ':${text(3)}' : ''}}',
      });
    }
    return result.toString();
  }

  /// Each edit has placeholders of its own, without variables in them, and some of those
  /// before.
  static String _editTemplate(Rng rng, int i) => [
    for (var j = rng.below(4); j >= 0; j--)
      switch (rng.below(6)) {
        0 => '\n\t',
        1 =>
          '\${${3 * i + 1}:a${rng.below(3) == 0 ? '\${${3 * i + 2}:b}' : ''}}',
        2 => '\$${1 + rng.below(3 * i + 2)}',
        3 => '\${${3 * i + 1}${_transforms[rng.below(3)]}}',
        4 => '\${${_variables[rng.below(_variables.length)]}:d}',
        _ => 'c ',
      },
  ].join();

  @override
  Object? generate(Rng rng) {
    String words(int max) => [
      for (var i = rng.below(max); i > 0; i--) _texts[rng.below(_texts.length)],
    ].join();
    List<int> range() {
      final line = 1 + rng.below(5);
      final column = 1 + rng.below(6);
      return rng.below(3) > 0
          ? [line, column, line, column]
          : [line, column, line + rng.below(2), column + rng.below(4)];
    }

    List<List<int>> ranges(int max) => [
      for (var i = rng.below(max); i >= 0; i--) range(),
    ];
    Map<String, Object?> options() => {
      if (rng.below(3) == 0) 'overwriteBefore': rng.below(3),
      if (rng.below(3) == 0) 'overwriteAfter': rng.below(3),
      if (rng.below(4) == 0) 'adjustWhitespace': false,
      if (rng.below(2) == 0) 'clipboardText': words(5),
    };
    List<Object?> insert() {
      if (rng.below(5) > 0) return ['insert', template(rng, 2, 1), options()];
      // They do not overlap.
      final edits = [
        for (var line = 1; line < 4; line++)
          if (rng.below(3) > 0) [line, 1 + rng.below(4)],
      ];
      return [
        'edits',
        [
          for (final (i, [line, column]) in edits.indexed)
            [
              [line, column, line, column + rng.below(3)],
              _editTemplate(rng, i),
              if (rng.below(3) == 0) rng.below(2) == 0,
            ],
          if (edits.isEmpty)
            [
              [1, 1, 1, 1],
              r'a$1',
            ],
        ],
        options(),
      ];
    }

    return {
      'text': words(16),
      'steps': [
        ['select', ranges(3)],
        insert(),
        for (var i = 2 + rng.below(8); i > 0; i--)
          switch (rng.below(16)) {
            0 || 1 || 2 || 3 || 4 => ['next'],
            5 || 6 => ['previous'],
            7 || 8 || 9 => [
              'type',
              const ['x', 'a', ' ', 'foo', '\n'][rng.below(5)],
            ],
            10 => ['cut'],
            11 => ['undo'],
            12 => ['select', ranges(3)],
            13 => insert(),
            _ => ['merge', template(rng, 2, 1), options()],
          },
      ],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final store = DisposableStore();
    final services = store.add(createEditorServices(store, []));
    final text = services.createText(
      input['text']! as String,
      options: editorTextOptions,
      uri: ResourceUri.file('/foo/bar.baz.txt'),
    );
    final editor = CodeEditor(services, text: text);
    editor.viewModel.hasFocus = true;
    Range toRange(Object? range) =>
        text.validateRange(switch ((range! as List).cast<int>()) {
          [final line, final column, final endLine, final endColumn] => Range(
            line,
            column,
            endLine,
            endColumn,
          ),
          _ => throw ArgumentError.value(range),
        });
    SnippetInsertOptions toOptions(Object? options) {
      options as Map<String, Object?>;
      return SnippetInsertOptions(
        overwriteBefore: options['overwriteBefore'] as int? ?? 0,
        overwriteAfter: options['overwriteAfter'] as int? ?? 0,
        adjustWhitespace: options['adjustWhitespace'] as bool? ?? true,
        clipboardText: options['clipboardText'] as String?,
      );
    }

    SnippetSession? session;
    try {
      return [
        for (final step in input['steps']! as List<Object?>)
          () {
            switch (step! as List<Object?>) {
              case ['select', final List<Object?> selections]:
                editor.selections = [
                  for (final selection in selections)
                    switch ((selection! as List).cast<int>()) {
                      [
                        final line,
                        final column,
                        final endLine,
                        final endColumn,
                      ] =>
                        Selection(line, column, endLine, endColumn),
                      _ => throw ArgumentError.value(selection),
                    },
                ];
              case ['type', final String typed]:
                editor.type(typed);
              case ['cut']:
                editor.cut();
              case ['undo']:
                text.undo();
              case ['insert', final String template, final options]:
                session?.dispose();
                session = SnippetSession(editor, template, toOptions(options))
                  ..insert();
              case ['edits', final List<Object?> edits, final options]:
                session?.dispose();
                final next = SnippetSession.ofEdits(editor, [
                  for (final edit in edits)
                    if (edit! as List<Object?> case [
                      final range,
                      final String template,
                      ...final more,
                    ])
                      SnippetEdit(
                        toRange(range),
                        template,
                        keepWhitespace: more.firstOrNull as bool?,
                      ),
                ], toOptions(options));
                session = next.insert() ? next : null;
              case ['merge', final String template, final options]:
                if (session case final session? when session.hasPlaceholder) {
                  session.merge(template, toOptions(options));
                }
              case ['next']:
                if (session case final session? when session.hasPlaceholder) {
                  session.next();
                }
              case ['previous']:
                if (session case final session? when session.hasPlaceholder) {
                  session.previous();
                }
            }
            final choice = session?.activeChoice;
            return [
              text.getValue(),
              [for (final selection in editor.selections) '$selection'],
              [
                for (final decoration in text.getAllDecorations())
                  if (decoration.options.className case final name?
                      when name.endsWith('snippet-placeholder'))
                    '${decoration.range} $name',
              ]..sort(),
              if (session case final session?) ...[
                session.hasPlaceholder,
                session.isAtFirstPlaceholder,
                session.isAtLastPlaceholder,
                session.hasChoice,
                choice == null
                    ? null
                    : [choice.choice.options, '${choice.range}'],
                session.isSelectionWithinPlaceholders,
                '${session.hasPlaceholder ? session.enclosingRange : null}',
              ],
            ];
          }(),
      ];
    } finally {
      session?.dispose();
      editor.dispose();
      text.dispose();
      store.dispose();
    }
  }
}
