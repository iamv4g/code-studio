import 'package:code_studio_parity/cursor_setup.dart';
import 'package:code_studio_parity/scenarios/indentation.dart';
import 'package:code_studio_parity/scenarios/lines_operations.dart';
import 'package:donaco/donaco.dart';

import 'measure.dart';

/// The same work as in `lines_operations.ts`: the commands that change whole
/// lines, through the view model and with the step to undo, which is taken back
/// each time.
void main() {
  tokenizationRegistry.register(
    TwoLanguages.names.first,
    const TwoLanguagesTokenizer(),
  );
  for (final lines in [100, 100000]) {
    final service = TwoLanguages([
      indentationLanguages[0],
      indentationLanguages[1],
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
    final editor = LinesEditor(model, viewModel);

    /// The cursors stand in every fifth line, or one selects [selected] lines.
    void rows(String name, int count, {int selected = 0}) {
      final first = lines ~/ 10 * 5 - count ~/ 2 * 5 + 3;
      final start = [
        for (var line = first; line < first + count * 5; line += 5)
          Selection.fromPositions(
            Position(line, 5),
            Position(line + selected, 6),
          ),
      ];
      for (final id in _ids) {
        measure('$lines lines, $name: ${id.split('.').last}', 1, (_) {
          viewModel.setSelections(kProgramSource, start, .notSet);
          editor.execute(id);
          model.undo();
        });
      }
    }

    rows('1 cursor', 1);
    if (lines > 5000) {
      rows('1000 cursors', 1000);
      rows('10000 selected', 1, selected: 10000);
    }
    check('$lines lines', model.getValue().sample);
    viewModel.dispose();
    model.dispose();
  }
}

const _ids = [
  'editor.action.copyLinesDownAction',
  'editor.action.duplicateSelection',
  'editor.action.moveLinesUpAction',
  'editor.action.moveLinesDownAction',
  'editor.action.indentLines',
  'editor.action.outdentLines',
  'editor.action.insertLineAfter',
  'editor.action.deleteLines',
  'deleteAllLeft',
  'deleteAllRight',
  'editor.action.joinLines',
  'editor.action.reverseLines',
  'editor.action.removeDuplicateLines',
  'editor.action.transpose',
  'editor.action.trimTrailingWhitespace',
];

extension on String {
  /// Something that shows a change of the text.
  int get sample {
    var result = length;
    for (var i = 0; i < length; i += 7) {
      result = (result * 31 + codeUnitAt(i)) % 1000003;
    }
    return result;
  }
}
