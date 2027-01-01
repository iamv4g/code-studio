import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/key_binding.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:test/test.dart';

import '../../../../test/browser/whole_editor.dart';
import '../../../../test/common/test_text_model.dart';

/// The commands and their keys, and what happens while somebody listens.
void main() {
  late TextModel model;
  late CodeEditor editor;
  late SnippetController controller;

  setUp(() {
    model = createTextModel('');
    editor = createWholeEditor('', model: model);
    editor.viewModel.hasFocus = true;
    controller = editor.getContribution(SnippetController.contribution)!;
  });

  /// How many decorations of a snippet there are.
  int places() => [
    for (final decoration in model.getAllDecorations())
      if (decoration.options.description.startsWith('snippet')) decoration,
  ].length;

  String? commandFor(KeyPress key) =>
      findKeyBinding(editor.services.keyBindings, key, editor)?.command.id;
  void press(KeyPress key) => editor.runCommand(commandFor(key)!);

  const tab = KeyPress(.tab);
  const back = KeyPress(.tab, shift: true);

  test('the keys', () {
    expect(commandFor(tab), 'tab');
    expect(commandFor(back), 'outdent');
    expect(commandFor(const KeyPress(.escape)), isNull);

    controller.insert(r'${1:a} ${2|b,c|} ${3:d}$0');
    expect(commandFor(back), 'outdent');
    expect(commandFor(tab), 'jumpToNextSnippetPlaceholder');
    press(tab);
    expect(editor.selection, const Selection(1, 3, 1, 4));
    expect(commandFor(back), 'jumpToPrevSnippetPlaceholder');
    press(back);
    expect(editor.selection, const Selection(1, 1, 1, 2));
    expect(commandFor(const KeyPress(.escape)), 'leaveSnippet');
    press(const KeyPress(.escape, shift: true));
    expect(controller.isInSnippet.get(), isFalse);
    expect(commandFor(tab), 'tab');
  });

  test('which key comes first', () {
    int? weightOf(KeyPress key) =>
        findKeyBinding(editor.services.keyBindings, key, editor)?.weight;
    controller
      ..insert(r'${1:a} ${2:b} ${3|c,d|}$0')
      ..next();
    expect(commandFor(back), 'jumpToPrevSnippetPlaceholder');
    expect(weightOf(tab), KeyBindingWeight.editorContrib + 30);
    expect(weightOf(back), KeyBindingWeight.editorContrib + 30);
    controller.next();
    expect(commandFor(back), 'jumpToPrevSnippetPlaceholder');
    expect(weightOf(back), KeyBindingWeight.editorContrib + 91);
  });

  test('an editor without snippets has no keys for them', () {
    final other = createWholeEditor(
      '',
      services: createTestServices(contributions: const []),
    );
    other.viewModel.hasFocus = true;
    for (final key in [tab, back]) {
      expect(findKeyBinding(SnippetCommands.keyBindings, key, other), isNull);
    }
  });

  test('shows where it goes', () {
    final revealed = RevealedRanges(editor);
    editor.updateOptions(EditorOptions(readOnly: true));
    controller.insert(r'${1:b}$0');
    expect(revealed.ranges, isEmpty);
    editor.updateOptions(EditorOptions(readOnly: false));
    controller.insert(r'a${1:b}$0');
    expect(revealed.ranges.last.$1, const Range(1, 2, 1, 3));
  });

  test('Escape leaves one cursor', () {
    controller.insert(r'$1 $1$0');
    expect(editor.selections, hasLength(2));
    editor.runCommand('leaveSnippet');
    expect(editor.selections, [const Selection(1, 1, 1, 1)]);
    expect(places(), 0);
  });

  test('a snippet can be accepted as it is', () {
    controller.insert(r'${1:a} ${2:b}${1/a/c/} $0 d');
    editor.runCommand('acceptSnippet');
    expect(model.getValue(), 'a bc  d');
    expect(editor.selections, [const Selection(1, 6, 1, 6)]);
    expect(controller.isInSnippet.get(), isFalse);
  });

  test('who shows the choices hears of them', () {
    final heard = <List<String>?>[];
    final states = <bool>[];
    final listeners = DisposableStore()
      ..add(
        autorun((reader) => heard.add(controller.choice.read(reader)?.options)),
      )
      ..add(
        autorun((reader) => states.add(controller.isInSnippet.read(reader))),
      );
    addTearDown(listeners.dispose);
    controller.insert(r'${1:a}${2|b,c|}$0');
    expect(controller.choiceRange, isNull);
    controller.next();
    expect(controller.choiceRange, const Range(1, 2, 1, 3));
    expect(model.getValueInRange(editor.selection), 'b');
    editor.type('c');
    expect(controller.choiceRange, const Range(1, 2, 1, 3));
    controller.next();
    expect(controller.choiceRange, isNull);
    expect(heard, [
      null,
      ['b', 'c'],
      null,
    ]);
    expect(states, [false, true, false]);
  });

  test('after the last place the user can go anywhere', () {
    var hasFired = false;
    controller.insert('a');
    expect(controller.enclosingRange, isNull);
    controller.insert(r'${1:b}$0');
    expect(controller.enclosingRange, const Range(1, 2, 1, 3));
    controller.next();
    expect(controller.enclosingRange, isNull);
    final listener = autorun((reader) {
      hasFired = controller.isInSnippet.read(reader);
    });
    addTearDown(listener.dispose);
    editor
      ..selection = const Selection(1, 2, 1, 3)
      ..type('x');
    expect(hasFired, isFalse);
  });

  group('undo', () {
    test('ends it when the snippet is gone', () {
      controller.insert(r'${1:a}b$0');
      editor.type('c');
      editor.runCommand('undo');
      expect(model.getValue(), 'ab');
      expect(controller.isInSnippet.get(), isTrue);
      editor.runCommand('undo');
      expect(model.getValue(), '');
      expect(controller.isInSnippet.get(), isFalse);
      expect(places(), 0);
    });

    test('takes only the inner snippet back', () {
      controller
        ..insert(r'(${1:a})$0')
        ..insert(r'[${1:b}]$0');
      expect(model.getValue(), '([b])');
      editor.runCommand('undo');
      expect(model.getValue(), '(a)');
      editor.runCommand('undo');
      expect(model.getValue(), '');
      expect(controller.isInSnippet.get(), isFalse);
    });

    test('takes a transform back with what comes after', () {
      controller.insert(r'${1:a} ${1/a/b/}$0');
      controller.next();
      expect(model.getValue(), 'a b');
      editor.type('c');
      editor.runCommand('undo');
      expect(model.getValue(), 'a b');
    });

    test('takes back only the snippet', () {
      void insert() => controller.insert('a');
      void apply() =>
          controller.apply(const [SnippetEdit(Range(1, 1, 1, 1), 'a')]);
      for (final change in [insert, apply]) {
        model.setValue('');
        editor.executeEdits('test', [
          SingleEditOperation.insert(const Position(1, 1), 'x'),
        ]);
        change();
        final text = model.getValue();
        editor
          ..executeEdits('test', [
            SingleEditOperation.insert(const Position(1, 1), 'y'),
          ])
          ..runCommand('undo');
        expect(model.getValue(), text);
        editor.runCommand('undo');
        expect(model.getValue(), 'x');
      }
    });

    group('and a redo', () {
      void undo() => editor.runCommand('undo');
      void redo() => editor.runCommand('redo');

      test('bring the snippet back with its places', () {
        controller.insert(r'${1:a} b ${2:c} ${1/a/X/} d$0');
        for (var i = 0; i < 2; i++) {
          undo();
          expect(controller.isInSnippet.get(), isFalse);
          expect(places(), 0);
          expect(commandFor(tab), 'tab');
          redo();
          expect(controller.isInSnippet.get(), isTrue);
          expect(places(), 4);
          expect(editor.selections, const [
            Selection(1, 1, 1, 2),
            Selection(1, 7, 1, 8),
          ]);
        }
        press(tab);
        expect(model.getValue(), 'a b c X d');
        expect(editor.selection, const Selection(1, 5, 1, 6));
        press(tab);
        expect(editor.selection, const Selection(1, 10, 1, 10));
        expect(controller.isInSnippet.get(), isFalse);
      });

      test('bring it back where the cursors do not move', () {
        controller.insert(r'$1 ab $2$0');
        undo();
        redo();
        press(tab);
        expect(editor.selection, const Selection(1, 5, 1, 5));
      });

      test('bring back what was typed too', () {
        controller.insert(r'${1:a} $1 ${2:b}$0');
        editor.type('xy');
        undo();
        undo();
        redo();
        redo();
        expect(model.getValue(), 'xy xy b');
        press(tab);
        expect(editor.selection, const Selection(1, 7, 1, 8));
      });

      test('bring it back from further behind', () {
        editor.type('x');
        editor.pushUndoStop();
        controller.insert(r'(${1:a} ${2:b})$0');
        undo();
        undo();
        expect(model.getValue(), '');
        redo();
        expect(controller.isInSnippet.get(), isFalse);
        redo();
        expect(model.getValue(), 'x(a b)');
        press(tab);
        expect(editor.selection, const Selection(1, 5, 1, 6));
      });

      test('bring back one into which another one went', () {
        void insertInner() => controller.insert(r'<${1:x} ${2:y}>$0');
        controller.insert(r'$1 ${2:b}$0');
        insertInner();
        for (var i = 0; i < 2; i++) {
          undo();
          undo();
          expect(model.getValue(), '');
          redo();
          expect(model.getValue(), ' b');
          expect(places(), 3);
          press(tab);
          expect(editor.selection, const Selection(1, 2, 1, 3));
          press(back);
          insertInner();
          press(tab);
          expect(model.getValue(), '<x y> b');
          expect(editor.selection, const Selection(1, 4, 1, 5));
          press(back);
        }
      });

      test('bring back several edits', () {
        model.setValue('a\nb');
        controller.apply(const [
          SnippetEdit(Range(1, 1, 1, 2), r'${1:x} ${2:y}'),
          SnippetEdit(Range(2, 1, 2, 2), r'${1:x}'),
        ]);
        undo();
        redo();
        expect(editor.selections, const [
          Selection(1, 1, 1, 2),
          Selection(2, 1, 2, 2),
        ]);
        press(tab);
        expect(editor.selection, const Selection(1, 3, 1, 4));
      });

      test('bring back nothing that the user had left', () {
        controller.insert(r'${1:a} ${2:b}$0');
        press(const KeyPress(.escape));
        undo();
        redo();
        expect(model.getValue(), 'a b');
        expect(controller.isInSnippet.get(), isFalse);
      });

      test('bring back nothing where somebody else has changed the text', () {
        final listener = editor.onDidChangeContent.listen((event) {
          if (!event.isUndoing &&
              !event.isRedoing &&
              model.getValue() == 'a b') {
            editor.executeEdits('test', [
              SingleEditOperation.insert(const Position(1, 1), '-'),
            ]);
          }
        });
        addTearDown(listener.dispose);
        controller.insert(r'${1:a} ${2:b}$0', undoStopAfter: false);
        undo();
        expect(model.getValue(), '');
        redo();
        expect(model.getValue(), '-a b');
        expect(controller.isInSnippet.get(), isFalse);
      });

      // Escape is for one that a redo would bring back.
      bool isKept() => commandFor(const KeyPress(.escape)) == 'leaveSnippet';

      test('bring nothing back after Escape', () {
        controller.insert(r'${1:a} ${2:b}$0');
        undo();
        expect(isKept(), isTrue);
        press(const KeyPress(.escape));
        expect(isKept(), isFalse);
        redo();
        expect(model.getValue(), 'a b');
        expect(controller.isInSnippet.get(), isFalse);
      });

      test('it is forgotten with the next edit, snippet or text', () {
        final other = createTextModel('');
        for (final change in <void Function()>[
          () => editor.type('x'),
          () => controller.insert('x'),
          () => controller.insert(r'${1:x}$0'),
          () => model.setValue('x'),
          () => editor.setText(other),
        ]) {
          controller.insert(r'${1:a} ${2:b}$0');
          undo();
          expect(isKept(), isTrue);
          change();
          if (controller.isInSnippet.get()) press(const KeyPress(.escape));
          expect(isKept(), isFalse);
        }
        // The old text no longer matters.
        model.redo();
        expect(controller.isInSnippet.get(), isFalse);
      });

      test('a move of the cursor does not matter', () {
        model.setValue('\n');
        editor.position = const Position(1, 1);
        controller.insert(r'${1:a} ${2:b}$0');
        undo();
        editor.position = const Position(2, 1);
        redo();
        press(tab);
        expect(editor.selection, const Selection(1, 3, 1, 4));
      });
    });

    test('without stops it is one with what was there before', () {
      editor.type('x');
      controller.insert('a', undoStopBefore: false, undoStopAfter: false);
      editor.executeEdits('test', [
        SingleEditOperation.insert(const Position(1, 1), 'y'),
      ]);
      editor.runCommand('undo');
      expect(model.getValue(), '');
    });
  });

  group('somebody who listens', () {
    test('ends it while the text changes', () {
      final listener = editor.onDidChangeContent.listen(
        (_) => controller.cancel(),
      );
      addTearDown(listener.dispose);
      controller.insert(r'${1:a}$0');
      expect(model.getValue(), 'a');
      expect(controller.isInSnippet.get(), isFalse);
      expect(places(), 0);
    });

    test('ends it when it begins', () {
      final listener = autorun((reader) {
        if (controller.isInSnippet.read(reader)) controller.cancel();
      });
      addTearDown(listener.dispose);
      controller.insert(r'${1|a,b|}$0');
      expect(controller.isInSnippet.get(), isFalse);
      expect(controller.choice.get(), isNull);
      expect(places(), 0);
    });

    test('shows another text while a transform is made', () {
      controller.insert(r'${1:a} ${1/a/b/}$0');
      final other = createTextModel('other');
      addTearDown(other.dispose);
      final listener = editor.onDidChangeContent.listen(
        (_) => editor.setText(other),
      );
      controller.next();
      listener.dispose();
      expect(editor.selections, [const Selection(1, 1, 1, 1)]);
      expect(controller.isInSnippet.get(), isFalse);
      expect(places(), 0);
      controller.insert(r'${1:c}$0');
      expect(other.getValue(), 'cother');
      editor.setText(null);
      expect(controller.isInSnippet.get(), isFalse);
      controller
        ..insert('a')
        ..next()
        ..cancel(resetSelection: true);
    });

    test('begins another one when one is accepted', () {
      var count = 0;
      final listener = autorun((reader) {
        if (!controller.isInSnippet.read(reader) && model.getValue() != '') {
          if (count++ == 0) controller.insert(r'${1:b}$0');
        }
      });
      addTearDown(listener.dispose);
      controller.insert(r'${1:a}$0');
      editor.runCommand('acceptSnippet');
      expect(model.getValue(), 'ab');
      expect(editor.selection, const Selection(1, 2, 1, 3));
      expect(controller.isInSnippet.get(), isTrue);
      expect(count, 1);
    });

    test('puts another snippet into the text while one comes', () {
      var isFirst = true;
      final listener = editor.onDidChangeContent.listen((_) {
        if (!isFirst) return;
        isFirst = false;
        controller.apply([const SnippetEdit(Range(1, 1, 1, 1), r'(${1:b})$0')]);
      });
      addTearDown(listener.dispose);
      controller.insert(r'${1:a}$0');
      expect(model.getValue(), '(b)a');
      expect(editor.selection, const Selection(1, 2, 1, 3));
      controller.next();
      expect(editor.selection, const Selection(1, 4, 1, 4));
      expect(controller.isInSnippet.get(), isFalse);
    });
  });

  test('two cursors that become one in a transform do not end it', () {
    controller.insert(r'${1/a//}${1/a//}-${2:b}$0');
    editor.type('a');
    controller.next();
    expect(editor.selection, isNot(const Selection(1, 1, 1, 1)));
  });

  test('an editor that is read-only', () {
    editor.updateOptions(EditorOptions(readOnly: true));
    controller.insert(r'${1:a}$0');
    expect(model.getValue(), '');
    expect(controller.isInSnippet.get(), isFalse);
    editor.updateOptions(EditorOptions(readOnly: false));
    controller.insert(r'${1:a}$0');
    expect(controller.isInSnippet.get(), isTrue);
  });

  test('a line between two edits loses the white space of its own', () {
    model.setValue('  foo\n  bar');
    editor
      ..selection = const Selection(1, 6, 1, 6)
      ..type('\n');
    expect(model.getValue(), '  foo\n  \n  bar');
    // It is only taken away when the cursor is beside an edit.
    editor.selection = const Selection(3, 3, 3, 3);
    controller.apply(const [
      SnippetEdit(Range(1, 3, 1, 3), r'${1:a}'),
      SnippetEdit(Range(3, 3, 3, 3), r'${1:a}'),
    ]);
    expect(model.getValue(), '  afoo\n\n  abar');
    expect(editor.selections, const [
      Selection(1, 3, 1, 4),
      Selection(3, 3, 3, 4),
    ]);
  });

  test('selections that touch, in any order', () {
    model.setValue('abcdef');
    editor.selections = const [Selection(1, 4, 1, 6), Selection(1, 1, 1, 4)];
    controller.insert(r'${1:$TM_SELECTED_TEXT}-$0');
    expect(model.getValue(), 'abc-de-f');
    expect(editor.selections, const [
      Selection(1, 5, 1, 7),
      Selection(1, 1, 1, 4),
    ]);
    editor.type('Z');
    expect(model.getValue(), 'Z-Z-f');
  });

  test('cursors of which one takes what is at the other', () {
    model.setValue('foo bar');
    editor.selections = const [Selection(1, 4, 1, 4), Selection(1, 3, 1, 3)];
    controller.insert(
      r'${1:$CURSOR_INDEX}-$0',
      options: const SnippetInsertOptions(overwriteBefore: 2),
    );
    final taken = [
      for (final it in editor.selections) model.getValueInRange(it),
    ];
    expect(taken, ['0', '1']);
  });

  test('a listener begins another snippet while edits take its place', () {
    controller.insert(r'${1:a}$0');
    var isFirst = true;
    final listener = autorun((reader) {
      if (controller.isInSnippet.read(reader) || !isFirst) return;
      isFirst = false;
      controller.insert(r'${1:b}$0');
    });
    addTearDown(listener.dispose);
    controller.apply(const [SnippetEdit(Range(1, 1, 1, 1), 'c')]);
    expect(model.getValue(), 'b');
    expect(controller.isInSnippet.get(), isTrue);
  });

  test('a listener disposes of the editor before edits are made', () {
    final other = CodeEditor(editor.services, text: model);
    final theirs = other.getContribution(SnippetController.contribution)!
      ..insert(r'${1:a}$0');
    final listener = autorun((reader) {
      if (!theirs.isInSnippet.read(reader)) other.dispose();
    });
    addTearDown(listener.dispose);
    theirs.apply(const [SnippetEdit(Range(1, 1, 1, 1), 'edit')]);
    expect(model.getValue(), 'a');
  });

  test('a listener always goes back', () {
    controller.insert(r'${1:a} ${2:b} ${3:c}$0');
    var count = 0;
    final listener = editor.onDidChangeCursor.listen((_) {
      if (count++ < 1000) controller.previous();
    });
    addTearDown(listener.dispose);
    controller.finish();
    expect(count, lessThan(100));
    expect(controller.isInSnippet.get(), isFalse);
  });

  test('a listener does something else before edits are made', () {
    final other = createTextModel('other');
    addTearDown(other.dispose);
    while (other.versionId < 10) {
      other.setValue('other');
    }
    void Function()? react;
    final listener = autorun((reader) {
      if (controller.isInSnippet.read(reader)) return;
      react?.call();
      react = null;
    });
    addTearDown(listener.dispose);
    for (final reaction in [
      () => controller.insert(r'${1:b}$0'),
      () => editor.setText(other),
      () => model.setValue('new'),
    ]) {
      editor.setText(model);
      controller.insert(r'${1:a}$0');
      while (model.versionId < other.versionId) {
        editor.type('x');
      }
      react = reaction;
      controller.apply(const [SnippetEdit(Range(1, 1, 1, 1), 'edit')]);
      expect(model.getValue(), isNot(contains('edit')));
      expect(other.getValue(), 'other');
      controller.cancel();
    }
  });

  test('edits that overlap do nothing', () {
    editor.type('abc');
    controller.apply(const [
      SnippetEdit(Range(1, 1, 1, 3), r'$1'),
      SnippetEdit(Range(1, 2, 1, 4), r'$1'),
    ]);
    expect(model.getValue(), 'abc');
    expect(controller.isInSnippet.get(), isFalse);
  });
}
