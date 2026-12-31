import 'package:code_studio_parity/cursor_setup.dart';
import 'package:code_studio_parity/scenarios/comments.dart';
import 'package:code_studio_parity/scenarios/indentation.dart';
import 'package:code_studio_parity/scenarios/lines_operations.dart';
import 'package:donaco/donaco.dart';

import 'measure.dart';

/// The same work as in `comments.ts`: the commands for comments, through the view
/// model and with the step to undo, which is taken back each time.
void main() {
  tokenizationRegistry.register(
    TwoLanguages.names.first,
    const TwoLanguagesTokenizer(),
  );
  for (final lines in [100, 100000]) {
    final service = TwoLanguages([
      for (final rule in commentRules.take(2))
        LanguageConfiguration(comments: rule),
    ]);
    final model = createModel(
      [
        for (var i = 0; i < lines; i += 5) ...[
          'function f$i(a, b) {',
          '    if (a > $i) {',
          '        const value$i = compute(${i * 7919 % 10007}, "text");',
          '    }',
          '}',
        ],
      ].join('\n'),
      service,
      languages: TwoLanguages.names,
    );
    model.tokenization.forceTokenization(model.lineCount);
    final viewModel = createViewContext(model, const {}, service).viewModel;
    final editor = LinesEditor(model, viewModel, commands: CommentCommands.all);

    /// The cursors stand in every fifth line, or one selects [selected] lines.
    void rows(String name, int count, {int selected = 0}) {
      final first = selected > 0 ? 1 : lines ~/ 10 * 5 - count ~/ 2 * 5 + 3;
      final start = [
        for (var line = first; line < first + count * 5; line += 5)
          Selection.fromPositions(
            Position(line, 5),
            Position(selected > 0 ? selected : line, selected > 0 ? 1 : 5),
          ),
      ];
      for (final command in CommentCommands.all) {
        final id = command.id;
        measure('$lines lines, $name: ${id.split('.').last}', 1, (_) {
          viewModel.setSelections(kProgramSource, start, .notSet);
          editor.execute(id);
          model.undo();
        });
      }
      // With comments there
      viewModel.setSelections(kProgramSource, start, .notSet);
      editor.execute(CommentCommands.toggleLineComment.id);
      measure('$lines lines, $name: commentLine again', 1, (_) {
        viewModel.setSelections(kProgramSource, start, .notSet);
        editor.execute(CommentCommands.toggleLineComment.id);
        model.undo();
      });
      model.undo();
    }

    rows('1 cursor', 1);
    if (lines > 5000) {
      rows('1000 cursors', 1000);
      rows('all selected', 1, selected: lines);
    }
    check('$lines lines', model.getValue().length);
    viewModel.dispose();
    model.dispose();
  }
}
