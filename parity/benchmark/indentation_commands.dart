import 'package:code_studio_parity/cursor_setup.dart';
import 'package:code_studio_parity/scenarios/indentation.dart';
import 'package:code_studio_parity/scenarios/lines_operations.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/indentation/browser/auto_indent_on_paste.dart';

import 'measure.dart';

/// The same work as in `indentation_commands.ts`: the commands for the indentation of
/// a text, through the view model and with the step to undo, which is taken back each
/// time.
void main() {
  tokenizationRegistry.register(
    TwoLanguages.names.first,
    const TwoLanguagesTokenizer(isLikeGrammar: true),
  );
  for (final lines in [100, 100000]) {
    // Right, and with every line at the start
    for (final isRight in [true, false]) {
      final service = TwoLanguages(indentationLanguages.take(2).toList());
      String indent(int count) => isRight ? ' ' * count : '';
      final model = createModel(
        [
          for (var i = 0; i < lines; i += 10) ...[
            'function f$i(a, b) {',
            '${indent(4)}if (a > $i) {',
            '${indent(8)}const value$i = compute(${i * 7919 % 10007}, "text");',
            '${indent(4)}}',
            '',
            '${indent(4)}/*',
            '${indent(4)} * A comment',
            '${indent(4)} */',
            '${indent(4)}return value$i;',
            '}',
          ],
        ].join('\n'),
        service,
        languages: TwoLanguages.names,
      );
      model.tokenization.forceTokenization(model.lineCount);
      final viewModel = createViewContext(model, const {}, service).viewModel;
      final editor = LinesEditor(
        model,
        viewModel,
        commands: IndentationCommands.all,
      );

      void row(String name, EditorCommand<Object?> command, int count) {
        final start = [
          for (var i = 0; i < count; i++)
            Selection.fromPositions(
              Position((lines ~/ 20 - count ~/ 2 + i) * 10 + 3, 1),
            ),
        ];
        final version = model.versionId;
        measure('$lines lines, ${isRight ? 'right' : 'wrong'}: $name', 1, (_) {
          viewModel.setSelections(kProgramSource, start, .notSet);
          editor.execute(command.id);
          if (model.versionId != version) model.undo();
        });
      }

      row('reindentlines', IndentationCommands.reindentLines, 1);
      const selected = IndentationCommands.reindentSelectedLines;
      row('reindentselectedlines', selected, 1);
      if (lines > 10000) {
        row('reindentselectedlines, 1000 cursors', selected, 1000);
      }
      if (isRight) {
        row('indentationToTabs', IndentationCommands.convertToTabs, 1);
        row('indentationToSpaces', IndentationCommands.convertToSpaces, 1);
      }
      if (!isRight) {
        // As if all of it had just been pasted
        final range = model.fullModelRange;
        measure('$lines lines, wrong: indent what is pasted', 1, (_) {
          viewModel.setSelections(kProgramSource, const [
            Selection(1, 1, 1, 1),
          ], .notSet);
          indentPastedText(editor, range, withinString: true);
          model.undo();
        });
      }
      check('$lines lines, $isRight', model.getValue().length);
      viewModel.dispose();
      model.dispose();
    }
  }
}
