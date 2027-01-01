import 'package:donaco/donaco.dart';

import '../scenario.dart';
import 'code_editor.dart' show createEditorServices, editorTextOptions;
import 'find_model.dart';

/// Covers the commands of `contrib/multicursor` that add cursors in other lines and go
/// from one cursor to the next, in an editor that can wrap its lines.
///
/// `parity/upstream/addCursors.ts` runs upstream's own actions.
class AddCursorsScenario extends Scenario {
  const AddCursorsScenario();

  @override
  String get name => 'addCursors';

  static const _words = [
    ...['a', 'ab', 'foo bar', ' ', '\t', '😀', 'ế', '한', 'xxxxxxxxxxxx', '\n'],
    ...['\n', '\n', '\n', '\n\n'],
  ];

  @override
  Object? generate(Rng rng) {
    String words(int max) => [
      for (var i = rng.below(max); i > 0; i--) _words[rng.below(_words.length)],
    ].join();
    List<int> selection() {
      final [line, column, ...] = FindModelScenario.generateRange(rng, 8);
      return rng.below(2) == 0
          ? [line, column, line, column]
          : [line, column, 1 + rng.below(8), 1 + rng.below(8)];
    }

    return {
      'text': words(24),
      'settings': {
        if (rng.below(12) == 0) 'readOnly': true,
        if (rng.below(5) == 0) 'multiCursorMergeOverlapping': false,
        if (rng.below(3) == 0) 'multiCursorLimit': 2 + rng.below(6),
        if (rng.below(2) == 0) ...{
          'wordWrap': 'wordWrapColumn',
          'wordWrapColumn': 8,
        },
      },
      'steps': [
        [
          'select',
          [selection()],
        ],
        for (var i = 2 + rng.below(8); i > 0; i--)
          switch (rng.below(12)) {
            0 || 1 => [
              'select',
              [for (var i = 1 + rng.below(4); i > 0; i--) selection()],
            ],
            2 => ['type', rng.below(3) == 0 ? '\n' : 'x'],
            3 => ['undo'],
            < 9 => [
              'run',
              AddCursorCommands.all[rng.below(2)].id,
              switch (rng.below(3)) {
                0 => {'logicalLine': false},
                1 => {'logicalLine': true},
                _ => null,
              },
            ],
            _ => ['run', AddCursorCommands.all[2 + rng.below(5)].id, null],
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
    );
    final editor = CodeEditor(
      services,
      text: text,
      options: .fromJson(input['settings']! as Map<String, Object?>),
    );
    editor.viewModel.hasFocus = true;
    try {
      return [
        for (final step in input['steps']! as List<Object?>)
          () {
            switch (step! as List<Object?>) {
              case ['select', final List<Object?> selections]:
                editor.selections = [
                  for (final selection in selections)
                    if ((selection! as List).cast<int>() case [
                      final line,
                      final column,
                      final endLine,
                      final endColumn,
                    ])
                      Selection(line, column, endLine, endColumn),
                ];
              case ['type', final String typed]:
                editor.type(typed);
              case ['undo']:
                text.undo();
              case ['run', final String id, final Object? arguments]:
                services.commands.execute(id, editor, arguments);
            }
            return [
              for (final state in editor.viewModel.cursorStates)
                '${state.modelState.selection} '
                    '${state.modelState.leftoverVisibleColumns} '
                    '${state.viewState.selection} '
                    '${state.viewState.leftoverVisibleColumns}',
              editor.viewModel.lastAddedCursorIndex,
              text.getValue(),
            ];
          }(),
      ];
    } finally {
      editor.dispose();
      text.dispose();
      store.dispose();
    }
  }
}
