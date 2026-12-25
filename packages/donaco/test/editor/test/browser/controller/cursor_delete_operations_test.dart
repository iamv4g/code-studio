import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/commands/replace_command.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/cursor/cursor_delete_operations.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:test/test.dart';

import '../test_code_editor.dart';

/// The ranges that `cut` deletes on [text], in the order of its commands. Null
/// is a command that does nothing.
List<Range?> _cut(
  String text,
  List<Selection> selections, {
  EditorOptions? options,
}) {
  late List<Range?> ranges;
  withTestCodeEditor(text, options: options, (editor) {
    final before = [...selections];
    final result = DeleteOperations(
      editor.viewModel.cursorConfig,
      editor.model,
    ).cut(selections);
    expect(selections, before, reason: 'the list of the caller changed');
    ranges = [
      for (final command in result.commands)
        if (command case ReplaceCommand(:final range))
          Range.fromPositions(range.startPosition, range.endPosition)
        else
          null,
    ];
  });
  return ranges;
}

/// Upstream has no order for selections that overlap, so the scenario
/// `cursorDelete` compares `cut` only with others. These are all kinds.
void main() {
  test('a pair is deleted together only if the option says so', () {
    for (final (option, isTyped, expected)
        in <(EditorAutoClosingEditStrategy, bool, bool)>[
          (.always, false, true),
          (.auto, false, false),
          (.auto, true, true),
          (.never, false, false),
          (.never, true, false),
        ]) {
      withTestCodeEditor('()', (editor) {
        expect(
          isAutoClosingPairDelete(
            editor.model,
            const [Selection(1, 2, 1, 2)],
            autoClosingDelete: option,
            autoClosingBrackets: .always,
            autoClosingQuotes: .always,
            autoClosingPairs: AutoClosingPairs([
              StandardAutoClosingPairConditional(
                const AutoClosingPairConditional(open: '(', close: ')'),
              ),
            ]),
            autoClosedCharacters: [if (isTyped) const Range(1, 2, 1, 3)],
          ),
          expected,
          reason: '$option, $isTyped',
        );
      });
    }
  });

  group('cut goes from the top to the bottom', () {
    test('with selections that are apart', () {
      expect(
        _cut('one two\nthree', const [
          Selection(2, 4, 2, 2),
          Selection(1, 1, 1, 3),
          Selection(1, 5, 1, 7),
        ]),
        const [Range(1, 1, 1, 3), Range(1, 5, 1, 7), Range(2, 2, 2, 4)],
      );
    });

    test('with selections that touch', () {
      expect(
        _cut('one two', const [
          Selection(1, 4, 1, 6),
          Selection(1, 6, 1, 8),
          Selection(1, 1, 1, 4),
        ]),
        const [Range(1, 1, 1, 4), Range(1, 4, 1, 6), Range(1, 6, 1, 8)],
      );
    });

    test('with a cursor at the end of a selection and at its start', () {
      // The cursors cut their line.
      expect(
        _cut('one two\n', const [
          Selection(1, 6, 1, 6),
          Selection(1, 3, 1, 6),
          Selection(1, 3, 1, 3),
        ]),
        const [Range(1, 1, 2, 1), Range(1, 3, 1, 6), Range(1, 1, 2, 1)],
      );
      expect(
        _cut(
          'one two\n',
          options: EditorOptions(emptySelectionClipboard: false),
          const [Selection(1, 6, 1, 6), Selection(1, 3, 1, 6)],
        ),
        const [Range(1, 3, 1, 6), null],
      );
    });

    test('with selections that overlap', () {
      // The one that ends first is first of two with the same start.
      const sorted = [
        Range(1, 1, 1, 5),
        Range(1, 2, 1, 4),
        Range(1, 2, 1, 8),
        Range(1, 3, 2, 2),
        Range(2, 1, 2, 3),
      ];
      final selections = [
        for (final range in sorted) Selection.fromRange(range, .ltr),
      ];
      for (final order in const [
        [0, 1, 2, 3, 4],
        [4, 3, 2, 1, 0],
        [2, 0, 4, 1, 3],
        [3, 4, 0, 2, 1],
        [1, 3, 0, 4, 2],
      ]) {
        expect(
          _cut('one two\nthree', [for (final i in order) selections[i]]),
          sorted,
          reason: '$order',
        );
      }
    });
  });
}
