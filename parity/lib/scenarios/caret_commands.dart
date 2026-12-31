import 'package:donaco/donaco.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import 'indentation.dart' show TwoLanguages;
import 'lines_operations.dart' show LinesEditor;

/// Covers `contrib/caretOperations`, `insertFinalNewLine`, `lineSelection` and
/// `wordPartOperations`: runs the commands one after the other in a view model, with
/// several cursors.
///
/// `parity/upstream/caretCommands.ts` runs upstream's own actions.
class CaretCommandsScenario extends Scenario {
  const CaretCommandsScenario();

  @override
  String get name => 'caretCommands';

  static const _commands = <EditorCommand<Object?>>[
    // Those that change the text by themselves come up more often.
    ...CaretCommands.all,
    ...CaretCommands.all,
    ...FinalNewLineCommands.all,
    ...LineSelectionCommands.all,
    WordPartCommands.cursorWordPartLeft,
    WordPartCommands.cursorWordPartLeftSelect,
    WordPartCommands.cursorWordPartRight,
    WordPartCommands.cursorWordPartRightSelect,
    WordPartCommands.deleteWordPartLeft,
    WordPartCommands.deleteWordPartRight,
  ];

  static const _texts = [
    ...['', ' ', '  ', '\t', 'a', 'ab', 'x y', 'fooBarBaz', 'FOOBar', '_'],
    ...['snake_case_var', 'IS_CAPS', 'a-kebab-case', '__', '-', 'ABc1De'],
    ...['😀', 'é', 'e\u0301', '👩‍👩‍👧', 'Việt', '();', '+=', '\u00a0', '한'],
  ];

  @override
  Object? generate(Rng rng) {
    T pick<T>(List<T> list) => list[rng.below(list.length)];
    return {
      'lines': [
        for (var i = 1 + rng.below(4); i > 0; i--)
          [for (var j = rng.below(5); j > 0; j--) pick(_texts)].join(),
      ],
      'eol': rng.below(4) == 0 ? '\r\n' : '\n',
      'options': {
        if (rng.below(4) == 0) 'multiCursorMergeOverlapping': false,
        if (rng.below(16) == 0) 'readOnly': true,
        if (rng.below(4) == 0) 'wordSeparators': pick(const ['', '.,', '_']),
      },
      'steps': [
        for (var i = 1 + rng.below(4); i > 0; i--) ...[
          if (rng.below(4) > 0) ['select', _selections(rng)],
          for (var j = 1 + rng.below(3); j > 0; j--) [pick(_commands).id, null],
          if (rng.below(6) == 0)
            [
              'type',
              pick(const ['x', '(', '\n']),
            ],
          if (rng.below(4) == 0) ...[
            ['undo', null],
            if (rng.below(2) == 0) ['redo', null],
          ],
        ],
      ],
    };
  }

  /// The place of the start of each selection, and the lines and the place of its
  /// end. Many are short and in one line, where they touch each other.
  static List<List<int>> _selections(Rng rng) {
    final lines = 1 + rng.below(3);
    return [
      for (var i = 1 + rng.below(rng.below(2) == 0 ? 5 : 2); i > 0; i--)
        switch ((rng.below(lines), rng.below(rng.below(3) == 0 ? 40 : 8))) {
          (final line, final column) => switch (rng.below(6)) {
            0 || 1 => [line, column, 0, column],
            2 => [line, column, rng.below(3), rng.below(20)],
            _ => [line, column, 0, column + 1 + rng.below(3)],
          },
        },
    ];
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final service = TwoLanguages(const [
      LanguageConfiguration(),
      LanguageConfiguration(),
    ]);
    final model = createModel(
      (input['lines']! as List<Object?>).join(input['eol']! as String),
      service,
      languages: TwoLanguages.names,
    );
    final viewModel = createViewContext(
      model,
      input['options']! as Map<String, Object?>,
      service,
    ).viewModel..hasFocus = true; // Undo brings the cursors back only with it.
    try {
      final editor = LinesEditor(model, viewModel, commands: _byId);
      return [
        for (final step in (input['steps']! as List).cast<List<Object?>>())
          editor.run(step),
      ];
    } finally {
      viewModel.dispose();
      model.dispose();
    }
  }

  static final _byId = {for (final command in _commands) command.id: command}
      .values
      .toList();
}
