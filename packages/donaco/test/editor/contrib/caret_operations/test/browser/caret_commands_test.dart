import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';

/// What [command] makes of [text], and where the cursors are then.
(String, List<Selection>) _run(
  EditorCommand<void> command,
  String text,
  List<Selection> selections, {
  bool merges = true,
}) {
  late (String, List<Selection>) result;
  withTestCodeEditor(
    text,
    options: EditorOptions(multiCursorMergeOverlapping: merges),
    (editor) {
      editor.selections = selections;
      command.execute(editor, null);
      result = (editor.value, editor.selections);
    },
  );
  return result;
}

void main() {
  const left = CaretCommands.moveSelectedTextLeft;
  const right = CaretCommands.moveSelectedTextRight;
  const transpose = CaretCommands.transposeLetters;

  void check(
    (String, List<Selection>) result,
    String text,
    List<Selection> selections,
  ) {
    expect(result.$1, text);
    expect(result.$2, selections);
  }

  group('selected text', () {
    test(
      'at the ends of a line, over a line break and without a selection',
      () {
        for (final (command, selection) in const [
          (left, Selection(2, 1, 2, 2)),
          (right, Selection(2, 2, 2, 4)),
          (left, Selection(1, 2, 2, 2)),
          (right, Selection(1, 2, 2, 2)),
          (left, Selection(2, 2, 2, 2)),
          (right, Selection(2, 2, 2, 2)),
        ]) {
          check(_run(command, 'abc\ndef\nghi', [selection]), 'abc\ndef\nghi', [
            selection,
          ]);
        }
      },
    );

    test('goes to both ends of a line', () {
      check(_run(left, 'xab', const [Selection(1, 4, 1, 2)]), 'abx', const [
        Selection(1, 1, 1, 3),
      ]);
      check(_run(right, 'abx', const [Selection(1, 1, 1, 3)]), 'xab', const [
        Selection(1, 2, 1, 4),
      ]);
    });

    // From here VS Code does something else, see port/notes/cursor.md.
    test('goes over whole characters', () {
      check(_run(left, 'x😀ab', const [Selection(1, 4, 1, 6)]), 'xab😀', const [
        Selection(1, 2, 1, 4),
      ]);
      check(
        _run(right, 'ab😀x', const [Selection(1, 1, 1, 3)]),
        '😀abx',
        const [Selection(1, 3, 1, 5)],
      );
      check(
        _run(left, 'xe\u0301ab', const [Selection(1, 4, 1, 6)]),
        'xabe\u0301',
        const [Selection(1, 2, 1, 4)],
      );
      check(
        _run(right, 'abe\u0301', const [Selection(1, 1, 1, 3)]),
        'e\u0301ab',
        const [Selection(1, 3, 1, 5)],
      );
    });

    test('selections that touch move as one', () {
      const touching = [Selection(1, 4, 1, 6), Selection(1, 2, 1, 4)];
      check(_run(left, 'xabcdy', touching), 'abcdxy', const [
        Selection(1, 3, 1, 5),
        Selection(1, 1, 1, 3),
      ]);
      check(_run(right, 'xabcdy', touching), 'xyabcd', const [
        Selection(1, 5, 1, 7),
        Selection(1, 3, 1, 5),
      ]);
      // The first one cannot.
      const atStart = [Selection(1, 1, 1, 3), Selection(1, 3, 1, 5)];
      check(_run(left, 'abcdy', atStart), 'abcdy', atStart);
      const inside = [Selection(1, 2, 1, 6), Selection(1, 3, 1, 4)];
      check(_run(left, 'xabcdy', inside, merges: false), 'abcdxy', const [
        Selection(1, 1, 1, 5),
        Selection(1, 2, 1, 3),
      ]);
    });

    test('several selections in a line', () {
      const apart = [Selection(1, 6, 1, 8), Selection(1, 3, 1, 5)];
      check(_run(left, 'x1ab2cd3', apart), 'xab1cd23', const [
        Selection(1, 5, 1, 7),
        Selection(1, 2, 1, 4),
      ]);
      check(_run(right, 'x1ab2cd3', apart), 'x12ab3cd', const [
        Selection(1, 7, 1, 9),
        Selection(1, 4, 1, 6),
      ]);
    });

    test('selections within one character share what is between them', () {
      const selections = [Selection(1, 2, 1, 4), Selection(1, 8, 1, 10)];
      check(
        _run(right, 'a👩\u200d👩\u200d👧b', selections),
        'a\u200d👩\u200d👩b👧',
        const [Selection(1, 6, 1, 8), Selection(1, 9, 1, 11)],
      );
      check(
        _run(left, 'a👩\u200d👩\u200d👧b', selections),
        '👩a👧\u200d👩\u200db',
        const [Selection(1, 1, 1, 3), Selection(1, 4, 1, 6)],
      );
    });

    test('a selection of several lines keeps its text', () {
      const before = [Selection(1, 1, 2, 1), Selection(2, 1, 2, 2)];
      check(_run(right, 'ab\ncd', before), 'ab\ndc', const [
        Selection(1, 1, 2, 1),
        Selection(2, 2, 2, 3),
      ]);
      const behind = [Selection(1, 4, 2, 2), Selection(1, 2, 1, 4)];
      check(_run(left, 'xabcd\nefgh', behind), 'abxcd\nefgh', const [
        Selection(1, 4, 2, 2),
        Selection(1, 1, 1, 3),
      ]);
      // VS Code takes a character out of it.
      const holding = [Selection(1, 2, 2, 3), Selection(2, 3, 2, 4)];
      check(_run(left, 'abcd\nefgh', holding), 'abcd\nefgh', holding);
      check(_run(right, 'xabcd\nefgh', behind), 'xabcd\nefgh', behind);
      // What is held holds the one that touches it.
      const chain = [
        Selection(1, 2, 2, 2),
        Selection(2, 1, 2, 3),
        Selection(2, 3, 2, 4),
      ];
      for (final command in [left, right]) {
        final result = _run(command, 'abc\ndefg', chain, merges: false);
        check(result, 'abc\ndefg', chain);
      }
      const inside = [Selection(1, 2, 3, 2), Selection(2, 2, 2, 3)];
      for (final command in [left, right]) {
        final result = _run(command, 'abc\ndef\nghi', inside, merges: false);
        check(result, 'abc\ndef\nghi', inside);
      }
    });

    test('a selection in each of two lines', () {
      const selections = [Selection(1, 2, 1, 6), Selection(2, 2, 2, 3)];
      check(_run(left, 'xabcd\nabc', selections), 'abcdx\nbac', const [
        Selection(1, 1, 1, 5),
        Selection(2, 1, 2, 2),
      ]);
      check(_run(right, 'xabcdy\nabc', selections), 'xyabcd\nacb', const [
        Selection(1, 3, 1, 7),
        Selection(2, 3, 2, 4),
      ]);
    });
  });

  group('transposed letters', () {
    test('are those around the cursor, or before it at the end of a line', () {
      for (final (text, cursor, expected, after) in const [
        ('abcd', Selection(1, 3, 1, 3), 'acbd', Selection(1, 4, 1, 4)),
        ('abcd', Selection(1, 5, 1, 5), 'abdc', Selection(1, 5, 1, 5)),
        ('ab', Selection(1, 2, 1, 2), 'ba', Selection(1, 3, 1, 3)),
        ('a😀b', Selection(1, 2, 1, 2), '😀ab', Selection(1, 4, 1, 4)),
        // The line break before a line is a character.
        ('ab\ncd', Selection(2, 1, 2, 1), 'abc\nd', Selection(2, 1, 2, 1)),
        ('ab\n', Selection(2, 1, 2, 1), 'a\nb', Selection(2, 2, 2, 2)),
        ('ab\nc', Selection(2, 2, 2, 2), 'abc\n', Selection(2, 1, 2, 1)),
      ]) {
        check(_run(transpose, text, [cursor]), expected, [after]);
      }
    });

    test('are none at the start of the text', () {
      for (final (text, cursor) in const [
        ('ab', Selection(1, 1, 1, 1)),
        ('a', Selection(1, 2, 1, 2)),
        ('a\nb', Selection(1, 2, 1, 2)),
        ('', Selection(1, 1, 1, 1)),
      ]) {
        withTestCodeEditor(text, (editor) {
          editor.selection = cursor;
          transpose.execute(editor, null);
          expect(editor.value, text);
          expect(editor.executed, isEmpty);
        });
      }
    });

    // VS Code moves this selection to the place of the cursor.
    test('leave a selection where it is', () {
      check(
        _run(transpose, 'abcd\nefgh', const [
          Selection(1, 1, 1, 3),
          Selection(2, 3, 2, 3),
        ]),
        'abcd\negfh',
        const [Selection(1, 1, 1, 3), Selection(2, 4, 2, 4)],
      );
    });

    test('are not there with one character before the end of the text', () {
      for (final text in ['', 'a', '\u{1f600}', 'e\u0301', 'a\nb']) {
        final column = text.split('\n').first.length + 1;
        withTestCodeEditor(text, (editor) {
          editor.model.pushEditOperations(null, const [
            SingleEditOperation(range: Range(1, 1, 1, 1), text: ''),
          ], null);
          final before = editor.model.versionId;
          editor.position = Position(1, column);
          transpose.execute(editor);
          expect(editor.value, text);
          expect(editor.model.versionId, before, reason: 'no step to undo');
        });
      }
    });

    test('leave a cursor at the start of the text where it is', () {
      check(
        _run(transpose, 'abcd\nefgh', const [
          Selection(1, 1, 1, 1),
          Selection(2, 3, 2, 3),
        ]),
        'abcd\negfh',
        const [Selection(1, 1, 1, 1), Selection(2, 4, 2, 4)],
      );
    });
  });

  test('each command is a step of its own to undo, and shows the cursors', () {
    void write(TestCodeEditor editor) => editor.model.pushEditOperations(null, [
      const SingleEditOperation(range: Range(2, 1, 2, 1), text: '!'),
    ], null);
    for (final command in CaretCommands.all) {
      withTestCodeEditor('abcd\n', (editor) {
        final selection = command == transpose
            ? const Selection(1, 3, 1, 3)
            : const Selection(1, 2, 1, 4);
        editor.selection = selection;
        write(editor);
        editor.viewModel.revealed.clear();
        command.executeJson(editor);
        final changed = editor.value;
        expect(changed, isNot('abcd\n!'));
        expect(editor.executed, [command.id]);
        expect(editor.viewModel.viewEvents, isNotEmpty);
        if (command != transpose) {
          expect(editor.viewModel.revealed, [
            ('all', kKeyboardSource, horizontally: true, minimally: false),
          ]);
        }
        write(editor);
        for (final value in [changed, 'abcd\n!', 'abcd\n']) {
          editor.model.undo();
          expect(editor.value, value, reason: command.id);
        }
      });
    }
  });

  test('text that cannot move also ends a step to undo, but shows nothing', () {
    withTestCodeEditor('abcd', (editor) {
      editor.selection = const Selection(1, 1, 1, 3);
      for (final text in ['x', 'y']) {
        editor.model.pushEditOperations(null, [
          SingleEditOperation(range: const Range(1, 5, 1, 5), text: text),
        ], null);
        left.execute(editor, null);
      }
      expect(editor.executed, isEmpty);
      expect(editor.viewModel.revealed, isEmpty);
      editor.model.undo();
      expect(editor.value, 'abcdx');
    });
  });

  test('all are off in a read-only editor', () {
    withTestCodeEditor('ab', options: EditorOptions(readOnly: true), (editor) {
      for (final command in CaretCommands.all) {
        expect(command.canRun(editor), isFalse, reason: command.id);
      }
    });
  });

  test('an editor has them, and the key', () {
    expect(CaretCommands.all.map((command) => command.id), [
      'editor.action.moveCarretLeftAction',
      'editor.action.moveCarretRightAction',
      'editor.action.transposeLetters',
    ]);
    expect(
      EditorServices.defaultKeyBindings,
      containsAll(CaretCommands.keyBindings),
    );
    final KeyBinding(:command, :keys, :mac, :linux, :weight) =
        CaretCommands.keyBindings.single;
    expect(
      (command, linux, weight),
      (transpose, null, KeyBindingWeight.editorContrib),
    );
    expect(keys, isEmpty);
    expect(mac, const [KeyPress(.keyT, winCtrl: true)]);
  });
}
