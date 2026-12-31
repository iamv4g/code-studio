import 'package:code_studio_parity/cursor_setup.dart';
import 'package:code_studio_parity/scenarios/indentation.dart';
import 'package:code_studio_parity/scenarios/lines_operations.dart';
import 'package:donaco/donaco.dart';

import 'measure.dart';

/// The same work as in `caretCommands.ts`: the commands around the cursors, through
/// the view model and with the step to undo, which is taken back each time.
void main() {
  const lines = 100000;
  const commands = [
    CaretCommands.moveSelectedTextLeft,
    CaretCommands.transposeLetters,
    LineSelectionCommands.expandLineSelection,
    WordPartCommands.cursorWordPartLeft,
    WordPartCommands.cursorWordPartRight,
    WordPartCommands.deleteWordPartLeft,
  ];
  final service = TwoLanguages(const [
    LanguageConfiguration(),
    LanguageConfiguration(),
  ]);
  final model = createModel(
    [
      for (var i = 0; i < lines; i += 5) ...[
        'function f$i(a, b) {',
        '    if (a > $i) {',
        '        const someValue$i = compute_it(${i * 7919 % 10007}, "text");',
        '    }',
        '}',
      ],
    ].join('\n'),
    service,
    languages: TwoLanguages.names,
  );
  final viewModel = createViewContext(model, const {}, service).viewModel;
  final editor = LinesEditor(
    model,
    viewModel,
    commands: [...commands, ...FinalNewLineCommands.all],
  );

  /// The cursors stand in every fifth line, before the last word of a name.
  void rows(String name, int count, List<EditorCommand<Object?>> commands) {
    final first = lines ~/ 10 * 5 - count ~/ 2 * 5 + 3;
    for (final EditorCommand(:id) in commands) {
      final length = id == CaretCommands.moveSelectedTextLeft.id ? 3 : 0;
      final start = [
        for (var line = first; line < first + count * 5; line += 5)
          Selection(line, 20, line, 20 + length),
      ];
      measure('$name: ${id.split('.').last}', 1, (_) {
        viewModel.setSelections(kProgramSource, start, .notSet);
        editor.execute(id);
        model.undo();
      });
    }
  }

  rows('1 cursor', 1, [...commands, ...FinalNewLineCommands.all]);
  rows('1000 cursors', 1000, commands);
  check('length', model.getValue().length);
  viewModel.dispose();
  model.dispose();
}
