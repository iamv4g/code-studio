import 'package:code_studio_parity/cursor_setup.dart';
import 'package:code_studio_parity/scenarios/indentation.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/cursor/command_executor.dart';
import 'package:donaco/src/editor/common/cursor/cursor_type_operations.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/languages.dart';

import 'measure.dart';

/// The same work as in `typing.ts`: keys that type, up to the new text and the
/// new cursors, with tokens and with rules like those of TypeScript.
void main() {
  tokenizationRegistry.register(
    TwoLanguages.names.first,
    const TwoLanguagesTokenizer(),
  );
  for (final (name, lines, tail) in [
    ('100 lines', 100, ''),
    ('100000 lines', 100000, ''),
    ('lines of 2000 characters', 100, ' + f(a)' * 280),
  ]) {
    final configurations = TwoLanguages([
      indentationLanguages[0],
      indentationLanguages[1],
    ]);
    final model = createModel(
      [
        for (var i = 0; i < lines; i += 5) ...[
          'function f$i(a, b) {',
          '    if (a > $i) {',
          '        const value$i = compute(${i * 7919 % 10007}, "text")$tail;',
          '    }',
          '}',
        ],
      ].join('\n'),
      configurations,
      languages: TwoLanguages.names,
    );
    model.tokenization.forceTokenization(model.lineCount);
    final operations = TypeOperations(
      CursorConfiguration(
        TwoLanguages.names.first,
        model.options,
        computeOptions(const {}),
        configurations,
      ),
      model,
    );

    /// Types [keys] with a cursor at the end of the third line of each of
    /// [count] blocks in the middle of the text, and takes it back.
    void type(String keys, int count) {
      final first = lines ~/ 10 * 5 - count ~/ 2 * 5 + 3;
      var selections = [
        for (var line = first; line < first + count * 5; line += 5)
          Selection.fromPositions(Position(line, model.getLineMaxColumn(line))),
      ];
      var type = EditOperationType.other;
      final closed = <Range>[];
      for (var i = 0; i < keys.length; i++) {
        final result = operations.type(type, selections, closed, keys[i]);
        if (result.shouldPushStackElementBefore) model.pushStackElement();
        selections = executeCommands(model, selections, result.commands)!;
        if (result.shouldPushStackElementAfter) model.pushStackElement();
        type = result.type;
        // As the view, which shows the line.
        for (final selection in selections) {
          model.tokenization.forceTokenization(selection.positionLineNumber);
        }
      }
      while (model.canUndo) {
        model.undo();
      }
    }

    void row(String key, String keys, int count) => measure(
      '$name, $count cursors: $key',
      keys.length * count,
      (_) => type(keys, count),
    );

    const letters = 'abcdefghijklmnopqrst';
    row('type a letter', letters, 1);
    row('type a bracket', '(((', 1);
    row('Enter and a letter', '\na\na', 1);
    if (lines > 5000) {
      row('type a letter', letters, 1000);
      row('type a bracket', '(((', 1000);
      row('Enter and a letter', '\na\na', 1000);
    }
    check(name, model.getValueLength());
    model.dispose();
  }
}
