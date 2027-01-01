import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/view_event_handler.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  Selection at(int line, int column) => .new(line, column, line, column);

  group('the cursors above and below', () {
    test('go up and down line by line, each time behind the last one', () {
      final editor = createWholeEditor('abc\nabc\nabc\nabc\nabc')
        ..selection = at(3, 2);
      AddCursorCommands.insertCursorAbove.execute(editor, true);
      AddCursorCommands.insertCursorAbove.execute(editor, true);
      expect(editor.selections, [at(3, 2), at(2, 2), at(1, 2)]);
      AddCursorCommands.insertCursorBelow.execute(editor, true);
      expect(editor.selections, [at(3, 2), at(4, 2), at(2, 2), at(1, 2)]);
    });

    test('are in a line of the view if the arguments say so', () {
      for (final (arguments, line, column) in [
        (null, 2, 1),
        ({'logicalLine': true}, 2, 1),
        ({'logicalLine': false}, 1, 11),
        ('something', 2, 1),
      ]) {
        final editor = createWholeEditor(
          '${'a' * 20}\nb',
          options: EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 10),
        );
        AddCursorCommands.insertCursorBelow.executeJson(editor, arguments);
        expect(editor.selections, [at(1, 1), at(line, column)]);
      }
    });

    test('begin a new step to undo', () {
      final editor = createWholeEditor('\n')
        ..type('a')
        ..type('b');
      AddCursorCommands.insertCursorBelow.execute(editor, true);
      editor.type('c');
      expect(editor.text.getValue(), 'abc\nc');
      editor.text.undo();
      expect(editor.text.getValue(), 'ab\n');
    });

    test('are not added where nobody can write', () {
      final editor = createWholeEditor(
        'a\nb\nc',
        options: EditorOptions(readOnly: true),
      )..selection = at(2, 1);
      for (final command in [
        AddCursorCommands.insertCursorBelow,
        AddCursorCommands.insertCursorAbove,
      ]) {
        // It keeps its key.
        expect(command.execute(editor, true).status, CommandStatus.ran);
        expect(editor.selections, [at(2, 1)]);
      }
    });

    test('scroll to the last one that was added', () {
      final editor = createWholeEditor('a\n' * 30)..selection = at(15, 1);
      final revealed = RevealedRanges(editor);
      AddCursorCommands.insertCursorAbove.execute(editor, true);
      AddCursorCommands.insertCursorBelow.execute(editor, true);
      expect(
        [
          for (final (range, _, _, horizontally: _) in revealed.ranges)
            range.startLineNumber,
        ],
        [14, 16],
      );
    });

    test('that are many stay when one more is added', () {
      final limited = EditorOptions(multiCursorLimit: 4);
      final warnings = <String>[];
      final services = createTestServices(notifications: _Warnings(warnings));
      final editor = createWholeEditor(
        'a\n' * 9,
        options: limited,
        services: services,
      )..selections = [at(3, 1), at(4, 1), at(5, 1)];
      AddCursorCommands.insertCursorBelow.execute(editor, true);
      expect(editor.selections, [at(3, 1), at(4, 1), at(5, 1), at(6, 1)]);
      AddCursorCommands.insertCursorBelow.execute(editor, true);
      expect(editor.selections, [at(3, 1), at(4, 1), at(5, 1), at(6, 1)]);
      expect(warnings, isEmpty);
      AddCursorCommands.insertCursorAbove.executeJson(editor, {
        'logicalLine': false,
      });
      expect(editor.selections, [at(3, 1), at(2, 1), at(4, 1), at(5, 1)]);
      expect(warnings, hasLength(1));
    });
  });

  group('in the lines of a selection', () {
    test('a cursor goes to the end of each', () {
      final editor = createWholeEditor('ab\n\nabcd\nxyz\nxyz')
        ..selections = [
          const Selection(1, 2, 3, 3),
          at(4, 1),
          const Selection(5, 1, 4, 3),
        ];
      AddCursorCommands.addCursorsToLineEnds.executeJson(editor);
      expect(editor.selections, [at(1, 3), at(2, 1), at(3, 3), at(4, 4)]);
    });

    test('nothing happens without a selection', () {
      final editor = createWholeEditor('ab\ncd')..selection = at(1, 2);
      AddCursorCommands.addCursorsToLineEnds.executeJson(editor);
      expect(editor.selections, [at(1, 2)]);
    });
  });

  test('cursors go to the bottom and to the top at the same columns', () {
    final editor = createWholeEditor('abcd\nabcd\nabcd\na\nabcd')
      ..selections = [const Selection(3, 2, 3, 4), at(1, 1)];
    AddCursorCommands.addCursorsToBottom.executeJson(editor);
    expect(editor.selections, [
      const Selection(3, 2, 3, 4),
      at(4, 2),
      const Selection(5, 2, 5, 4),
    ]);
    editor.selections = [const Selection(3, 2, 3, 4), at(5, 1)];
    AddCursorCommands.addCursorsToTop.executeJson(editor);
    expect(editor.selections, [
      const Selection(3, 2, 3, 4),
      const Selection(2, 2, 2, 4),
      const Selection(1, 2, 1, 4),
    ]);
  });

  test('the user is told only if there would be more cursors than there can '
      'be', () {
    for (final (command, start) in [
      (AddCursorCommands.addCursorsToLineEnds, const Selection(1, 1, 5, 2)),
      (AddCursorCommands.addCursorsToBottom, at(1, 1)),
      (AddCursorCommands.addCursorsToTop, at(5, 1)),
    ]) {
      for (final (limit, count) in [(3, 1), (4, 1), (5, 0), (6, 0)]) {
        final warnings = <String>[];
        final editor = createWholeEditor(
          'a\na\na\na\na',
          options: EditorOptions(multiCursorLimit: limit),
          services: createTestServices(notifications: _Warnings(warnings)),
        )..selection = start;
        command.executeJson(editor);
        expect(editor.selections, hasLength(limit > 5 ? 5 : limit));
        expect(warnings, hasLength(count), reason: '${command.id} $limit');
      }
    }
    // Also with the limit between two selections.
    final warnings = <String>[];
    final editor = createWholeEditor(
      'aa\naa\naa\naa',
      options: EditorOptions(multiCursorLimit: 2),
      services: createTestServices(notifications: _Warnings(warnings)),
    )..selections = const [Selection(1, 1, 2, 3), Selection(3, 1, 4, 2)];
    AddCursorCommands.addCursorsToLineEnds.executeJson(editor);
    expect(editor.selections, [at(1, 3), at(2, 3)]);
    expect(warnings, hasLength(1));
  });

  group('the first cursor', () {
    test('is the next one or the one before', () {
      final editor = createWholeEditor('a\n' * 40)
        ..selections = [at(2, 1), at(20, 1), at(30, 1)];
      final revealed = _RevealedCursors(editor);
      AddCursorCommands.focusNextCursor.executeJson(editor);
      expect(editor.selections, [at(20, 1), at(30, 1), at(2, 1)]);
      AddCursorCommands.focusPreviousCursor.executeJson(editor);
      AddCursorCommands.focusPreviousCursor.executeJson(editor);
      expect(editor.selections, [at(30, 1), at(2, 1), at(20, 1)]);
      expect(revealed.ranges, [(20, true), (2, true), (30, true)]);
    });

    test('stays where nobody can write', () {
      final editor = createWholeEditor(
        'a\nb',
        options: EditorOptions(readOnly: true),
      )..selections = [at(2, 1), at(1, 1)];
      AddCursorCommands.focusNextCursor.executeJson(editor);
      AddCursorCommands.focusPreviousCursor.executeJson(editor);
      expect(editor.selections, [at(2, 1), at(1, 1)]);
    });
  });

  group('a screen reader', () {
    late List<String> said;
    late CodeEditor editor;
    void start(String text, [EditorOptions? options]) {
      said = [];
      editor = createWholeEditor(
        text,
        options: options,
        services: createTestServices(announce: said.add),
      );
    }

    test('says where a cursor is new', () {
      start('abc\nabc\nabc');
      editor.selection = at(1, 3);
      AddCursorCommands.insertCursorBelow.execute(editor, true);
      AddCursorCommands.insertCursorBelow.execute(editor, true);
      AddCursorCommands.insertCursorBelow.execute(editor, true);
      expect(said, [
        'Cursor added: line 2 column 3',
        'Cursor added: line 3 column 3',
      ]);
      editor.selection = const Selection(1, 2, 3, 2);
      AddCursorCommands.addCursorsToLineEnds.executeJson(editor);
      expect(
        said.last,
        'Cursors added: line 1 column 4, line 2 column 4, line 3 column 2',
      );
    });

    test('says the line of the text and not that of the view', () {
      start(
        '${'a' * 25}\nb',
        EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 10),
      );
      AddCursorCommands.insertCursorBelow.execute(editor, true);
      expect(said, ['Cursor added: line 2 column 1']);
    });

    test('says nothing of another text that a listener shows', () {
      for (final hasOther in [true, false]) {
        for (final command in [
          AddCursorCommands.insertCursorBelow,
          AddCursorCommands.addCursorsToBottom,
        ]) {
          start('abc\nabc');
          final other = hasOther ? editor.services.createText('x\ny') : null;
          if (other != null) addTearDown(other.dispose);
          editor.onDidChangeCursor.listen((_) {
            if (editor.selections.length > 1) editor.setText(other);
          });
          command.executeJson(editor);
          expect(editor.hasOpenText, hasOther);
          expect(said, isEmpty);
        }
      }
    });

    test('does not say more than anybody listens to', () {
      for (final (added, end) in [
        (100, 'line 101 column 1'),
        (101, 'line 101 column 1, …'),
      ]) {
        start('\n' * added);
        AddCursorCommands.addCursorsToBottom.executeJson(editor);
        // The first one was there before.
        expect(said.single, startsWith('Cursors added: line 2 column 1, '));
        expect(said.single, endsWith(', $end'));
      }
    });

    test('says nothing if the cursors only change their places in the '
        'list', () {
      start('a\nb\nc');
      editor.selections = [at(1, 1), at(2, 1), at(3, 1)];
      AddCursorCommands.focusNextCursor.executeJson(editor);
      expect(said, isEmpty);
    });
  });

  test('the keys of each system', () {
    const above = 'editor.action.insertCursorAbove';
    const below = 'editor.action.insertCursorBelow';
    const lineEnds = 'editor.action.insertCursorAtEndOfEachLineSelected';
    expect(
      {
        for (final system in OperatingSystem.values)
          system: {
            for (final binding in AddCursorCommands.keyBindings)
              for (final key in binding.keysOn(system))
                key.labelOn(system): binding.command.id,
          },
      },
      {
        OperatingSystem.macintosh: {
          '⌥⌘↑': above,
          '⌥⌘↓': below,
          '⇧⌥I': lineEnds,
        },
        OperatingSystem.windows: {
          'Ctrl+Alt+UpArrow': above,
          'Ctrl+Alt+DownArrow': below,
          'Shift+Alt+I': lineEnds,
        },
        OperatingSystem.linux: {
          'Shift+Alt+UpArrow': above,
          'Ctrl+Shift+UpArrow': above,
          'Shift+Alt+DownArrow': below,
          'Ctrl+Shift+DownArrow': below,
          'Shift+Alt+I': lineEnds,
        },
      },
    );
    expect(
      AddCursorCommands.keyBindings.map((binding) => binding.weight).toSet(),
      {KeyBindingWeight.editorContrib},
    );
  });
}

/// The first line of the cursors that a view would be asked to show, and whether it would
/// also scroll to the side.
class _RevealedCursors(CodeEditor editor) extends ViewEventHandler {
  this {
    editor.viewModel.addViewEventHandler(this);
    addTearDown(dispose);
  }

  final List<(int, bool)> ranges = [];

  @override
  void handleEvents(List<ViewEvent> events) => ranges.addAll([
    for (final event in events.whereType<ViewRevealSelectionsRequestEvent>())
      (event.selections.single.startLineNumber, event.revealsHorizontally),
  ]);
}

class _Warnings(final List<String> _said) implements INotificationService {
  @override
  void warn(String message) => _said.add(message);

  @override
  void error(Object error) => fail('$error');

  @override
  void warnWithChoices(
    NotificationText message,
    List<({String label, void Function() run})> choices,
  ) => _said.add('limit');
}
