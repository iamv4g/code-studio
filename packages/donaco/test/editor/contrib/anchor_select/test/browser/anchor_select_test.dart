// Upstream: src/vs/editor/contrib/anchorSelect/test/browser/anchorSelect.test.ts
import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  const set = SelectionAnchorCommands.setSelectionAnchor;
  const goTo = SelectionAnchorCommands.goToSelectionAnchor;
  const select = SelectionAnchorCommands.selectFromAnchorToCursor;
  const cancel = SelectionAnchorCommands.cancelSelectionAnchor;
  const needAnchor = [goTo, select, cancel];

  Position? anchorOf(CodeEditor editor) =>
      editor.getContribution(SelectionAnchor.contribution)!.position;

  /// What an editor of the same text shows, or [editor] itself.
  List<Range> shown(CodeEditor editor, {CodeEditor? by}) => [
    for (final decoration in editor.text.getAllDecorations(
      ownerId: (by ?? editor).id,
    ))
      if (decoration.options.className == 'selection-anchor') decoration.range,
  ];

  group('SelectionAnchorController', () {
    test('Go to Selection Anchor reveals the anchor', () {
      final editor = createWholeEditor(
        [for (var i = 1; i <= 100; i++) 'line $i'].join('\n'),
      )..position = const Position(1, 1);
      set.execute(editor, null);
      editor.position = const Position(50, 1);
      final reveals = RevealedRanges(editor);
      goTo.execute(editor, null);
      expect(editor.position, const Position(1, 1));
      expect(reveals.ranges, const [
        (
          Range(1, 1, 1, 1),
          VerticalRevealType.centerIfOutsideViewport,
          ScrollType.smooth,
          horizontally: true,
        ),
      ]);
    });
  });

  test('is set at the first cursor, and tells it', () {
    final announced = <String>[];
    final editor = createWholeEditor(
      'abc\ndef',
      services: createTestServices(announce: announced.add),
    )..selections = const [Selection(2, 1, 2, 3), Selection(1, 1, 1, 1)];
    for (final command in needAnchor) {
      expect(command.canRun(editor), false, reason: command.id);
    }
    set.execute(editor, null);
    expect(announced, ['Anchor set at 2:3']);
    expect(shown(editor), const [Range(2, 3, 2, 3)]);
    for (final command in needAnchor) {
      expect(command.canRun(editor), true, reason: command.id);
    }

    editor.position = const Position(1, 2);
    set.execute(editor, null);
    expect(shown(editor), const [Range(1, 2, 1, 2)], reason: 'there is one');
  });

  test('selects from it to the cursor, and is gone then', () {
    final editor = createWholeEditor('abc\ndef')
      ..position = const Position(2, 2);
    set.execute(editor, null);
    editor.selections = const [Selection(1, 1, 1, 3), Selection(2, 1, 2, 1)];
    final reveals = RevealedRanges(editor);
    select.execute(editor, null);
    expect(editor.selections, const [Selection(2, 2, 1, 3)]);
    expect(reveals.ranges, isEmpty);
    expect(anchorOf(editor), null);
    expect(shown(editor), isEmpty);
    expect(select.canRun(editor), false);
  });

  test('follows the text, and does not grow when somebody types at it', () {
    final editor = createWholeEditor('abc')..position = const Position(1, 2);
    set.execute(editor, null);
    void insert(Range range, String text) =>
        editor.text.applyEdits([SingleEditOperation(range: range, text: text)]);
    insert(const Range(1, 1, 1, 1), 'x\n');
    expect(anchorOf(editor), const Position(2, 2));
    insert(const Range(2, 2, 2, 2), 'yy');
    expect(shown(editor).single.isEmpty, true);
    insert(const Range(2, 1, 2, 6), '');
    expect(anchorOf(editor), const Position(2, 1));
  });

  test('is gone without a trace when it is cancelled', () {
    final editor = createWholeEditor('abc');
    set.execute(editor, null);
    cancel.execute(editor, null);
    expect(shown(editor), isEmpty);
    for (final command in needAnchor) {
      expect(command.canRun(editor), false, reason: command.id);
      command.execute(editor, null);
    }
    expect(editor.position, const Position(1, 1));
  });

  test('stays behind when the editor gets another text', () {
    final services = createTestServices();
    final editor = createWholeEditor('abc', services: services);
    final CodeEditor(:text) = editor;
    final other = services.createText('def');
    addTearDown(other.dispose);
    set.execute(editor, null);
    editor.setText(other);
    expect(anchorOf(editor), null);
    set.execute(editor, null);
    expect(shown(editor), hasLength(1));
    editor.setText(text);
    expect(anchorOf(editor), null);
    expect(shown(editor), isEmpty);
  });

  test('is not taken for a decoration of another text with the same id', () {
    final services = createTestServices();
    final editor = createWholeEditor('abc', services: services);
    set.execute(editor, null);
    for (var i = 0; i < 60; i++) {
      final other = services.createText('def');
      addTearDown(other.dispose);
      other.deltaDecorations(const [], [
        ModelDeltaDecoration(
          range: const Range(1, 2, 1, 3),
          options: ModelDecorationOptions(description: 'test'),
        ),
      ]);
      editor.setText(other);
      expect(anchorOf(editor), null, reason: '$i');
    }
  });

  test('is not there without a text', () {
    final announced = <String>[];
    final editor = createWholeEditor(
      'abc',
      services: createTestServices(announce: announced.add),
    )..setText(null);
    set.execute(editor, null);
    expect(announced, isEmpty);
    expect(cancel.canRun(editor), false);
  });

  test('only its editor shows it', () {
    final services = createTestServices();
    final one = createWholeEditor('abc', services: services);
    final other = CodeEditor(services, text: one.text);
    addTearDown(other.dispose);
    set.execute(one, null);
    expect(shown(one), hasLength(1));
    expect(shown(one, by: other), isEmpty);
    expect(select.canRun(other), false);
  });

  group('when who hears of the mark', () {
    /// Runs [command], and [answer] when it is first heard of.
    void run(
      CodeEditor editor,
      EditorCommand<void> command,
      void Function() answer,
    ) {
      var isAnswered = false;
      final listener = editor.onDidChangeDecorations.listen((_) {
        if (isAnswered) return;
        isAnswered = true;
        answer();
      });
      addTearDown(listener.dispose);
      command.execute(editor, null);
      expect(isAnswered, true);
    }

    test('sets it again, there is one', () {
      final editor = createWholeEditor('abc\ndef');
      run(editor, set, () {
        editor.position = const Position(2, 2);
        set.execute(editor, null);
      });
      expect(shown(editor), const [Range(2, 2, 2, 2)]);
      expect(anchorOf(editor), const Position(2, 2));
      cancel.execute(editor, null);
      expect(shown(editor), isEmpty);
    });

    test('selects from it, it has done its work, also the first one', () {
      final editor = createWholeEditor('abc\ndef')
        ..position = const Position(1, 2);
      for (var i = 0; i < 2; i++) {
        run(editor, set, () {
          editor.position = const Position(2, 3);
          expect(select.canRun(editor), true);
          select.execute(editor, null);
        });
        expect(editor.selection, const Selection(1, 2, 2, 3));
        expect(shown(editor), isEmpty);
        expect(select.canRun(editor), false);
        // Now one is there from before, at another place.
        editor.position = const Position(1, 1);
        set.execute(editor, null);
        editor.position = const Position(1, 2);
      }
    });

    test('cancels it, there is none', () {
      final editor = createWholeEditor('abc');
      run(editor, set, () => cancel.execute(editor, null));
      expect(shown(editor), isEmpty);
      expect(anchorOf(editor), null);
    });

    test('sets one while it is cancelled, that one stays', () {
      final editor = createWholeEditor('abc');
      set.execute(editor, null);
      run(editor, cancel, () {
        editor.position = const Position(1, 3);
        set.execute(editor, null);
      });
      expect(shown(editor), const [Range(1, 3, 1, 3)]);
      expect(anchorOf(editor), const Position(1, 3));
    });
  });

  test('its look says what it is', () {
    final editor = createWholeEditor('abc');
    set.execute(editor, null);
    final options = editor.text
        .getAllDecorations()
        .firstWhere((d) => d.options.className == 'selection-anchor')
        .options;
    expect(options.hoverMessage?.single.value, 'Selection Anchor');
    expect(
      options.stickiness,
      TrackedRangeStickiness.neverGrowsWhenTypingAtEdges,
    );
  });

  test('has its commands and keys, unless an application left it out', () {
    final without = createWholeEditor(
      '',
      services: createTestServices(contributions: const []),
    );
    expect(
      [for (final command in SelectionAnchorCommands.all) command.id],
      [
        'editor.action.setSelectionAnchor',
        'editor.action.goToSelectionAnchor',
        'editor.action.selectFromAnchorToCursor',
        'editor.action.cancelSelectionAnchor',
      ],
    );
    for (final command in SelectionAnchorCommands.all) {
      expect(command.canRun(without), false);
      command.execute(without, null);
    }
    expect(
      EditorServices.defaultKeyBindings,
      containsAll(SelectionAnchorCommands.keyBindings),
    );
    const k = KeyPress(.keyK, ctrlCmd: true);
    const expected = [
      (set, [k, KeyPress(.keyB, ctrlCmd: true)]),
      (select, [k, k]),
      (cancel, [KeyPress(.escape)]),
    ];
    const bindings = SelectionAnchorCommands.keyBindings;
    expect(bindings, hasLength(expected.length));
    for (final (i, (command, keys)) in expected.indexed) {
      final binding = bindings[i];
      expect(binding.command, command);
      expect(binding.keys, keys, reason: command.id);
      expect((binding.mac, binding.linux), (null, null));
      expect(binding.weight, KeyBindingWeight.editorContrib);
    }
  });
}
