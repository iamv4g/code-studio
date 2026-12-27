@TestOn('vm')
library;

import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';
import '../../../../support/test_input.dart';

void main() {
  setUpAll(loadTestFont);

  void testInput(
    String name,
    String text,
    Future<void> Function(
      WidgetTester tester,
      TestEditor editor,
      TestSystem system,
    )
    body,
  ) => testWidgets(name, (tester) async {
    final editor = TestEditor(text);
    addTearDown(editor.dispose);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    final system = TestSystem(tester);
    await showInput(tester, editor);
    await body(tester, editor, system);
    await tester.pump(const Duration(seconds: 1));
  });

  testInput('the system gets the line and changes nothing of itself', 'one', (
    tester,
    editor,
    system,
  ) async {
    expect(
      system.value,
      const TextEditingValue(text: 'one', selection: .collapsed(offset: 0)),
    );
    expect(system.configuration, containsPair('enableDeltaModel', true));
    expect(system.configuration, containsPair('autocorrect', false));
    expect(system.configuration, containsPair('enableSuggestions', false));
    expect(system.configuration, containsPair('smartDashesType', '0'));
    expect(system.configuration, containsPair('smartQuotesType', '0'));
    expect(system.configuration, containsPair('viewId', tester.view.viewId));
  });

  testInput('typing changes the text', 'one', (tester, editor, system) async {
    system.calls.clear();
    for (final letter in ['t', 'w', 'ô', '😀', ' ']) {
      await system.type(letter);
    }
    expect(editor.model.getValue(), 'twô😀 one');
    expect(editor.viewModel.selections, const [Selection(1, 7, 1, 7)]);
    // The system knows all that already.
    expect(system.calls, isEmpty);
  });

  // The Telex of macOS replaces the word before the cursor and composes nothing.
  Future<void> typeDuong(TestSystem system, int start) async {
    for (final letter in ['d', 'đ', 'u', 'o', 'đươ', 'n', 'g', 'đường']) {
      final TextSelection(baseOffset: cursor) = system.value.selection;
      await system.type(
        letter,
        range: letter.startsWith('đ')
            ? TextRange(start: start, end: cursor)
            : null,
      );
    }
  }

  testInput('keys and a click right behind a word of Telex', 'Mot hai ba ', (
    tester,
    editor,
    system,
  ) async {
    final previous = operatingSystem;
    addTearDown(() => operatingSystem = previous);
    operatingSystem = .macintosh;
    final mouse = ViewController(TestCommandEditor(editor));
    mouse.moveTo(const Position(1, 12));
    await tester.idle();
    system.calls.clear();
    await typeDuong(system, 11);
    expect(editor.model.getValue(), 'Mot hai ba đường');
    expect(system.calls, isEmpty);

    await pressKey(tester, 'ArrowLeft');
    await system.type('x');
    expect(editor.model.getValue(), 'Mot hai ba đườnxg');
    await pressKey(tester, 'Backspace');
    await pressKey(tester, 'End');
    await system.type('\n');
    await typeDuong(system, system.value.selection.baseOffset);
    expect(editor.model.getValue(), 'Mot hai ba đường\nđường');

    mouse.moveTo(const Position(1, 4));
    await tester.idle();
    await typeDuong(system, 3);
    expect(editor.model.getValue(), 'Motđường hai ba đường\nđường');
    await pressKey(tester, 'KeyZ', ['ctrlCmd']);
    expect(editor.model.getValue(), 'Mot hai ba đường\nđường');
  });

  testInput('two spaces of macOS are no full stop', 'x', (
    tester,
    editor,
    system,
  ) async {
    final previous = operatingSystem;
    addTearDown(() => operatingSystem = previous);
    operatingSystem = .macintosh;
    await pressKey(tester, 'End');
    await system.type(' ');
    await system.type('. ', range: const TextRange(start: 1, end: 2));
    expect(editor.model.getValue(), 'x  ');
    expect(system.value.text, 'x  ');
    expect(system.value.selection.baseOffset, 3);
  });

  testInput('Enter and a replacement change the text', 'cafe x', (
    tester,
    editor,
    system,
  ) async {
    for (var i = 0; i < 4; i++) {
      await pressKey(tester, 'ArrowRight');
    }
    await system.type('é', range: const TextRange(start: 3, end: 4));
    expect(editor.model.getValue(), 'café x');
    await system.type('\n');
    await system.call(
      'TextInputClient.performAction',
      'TextInputAction.newline',
    );
    expect(editor.model.getValue(), 'café\n x');
    expect(
      system.value,
      const TextEditingValue(text: ' x', selection: .collapsed(offset: 0)),
    );
  });

  testInput('a text in the place of its beginning is typed whole', 'to', (
    tester,
    editor,
    system,
  ) async {
    for (final (text, expected) in [('t', 'to'), ('tiếng', 'tiếngo')]) {
      await pressKey(tester, 'Home');
      await pressKey(tester, 'ArrowRight', ['shift']);
      await system.type(text);
      expect(editor.model.getValue(), expected);
      expect(editor.viewModel.selections, [
        Selection(1, text.length + 1, 1, text.length + 1),
      ]);
    }
  });

  testInput('a letter over the same letter puts the cursor behind it', 'cafe', (
    tester,
    editor,
    system,
  ) async {
    editor.viewModel.setSelections('test', const [Selection(1, 4, 1, 5)]);
    await tester.pump();
    await system.type('e');
    await system.type('x');
    expect(editor.model.getValue(), 'cafex');
  });

  testInput('deletes and moves the cursor', 'abcdef', (
    tester,
    editor,
    system,
  ) async {
    await system.type('', range: const TextRange(start: 0, end: 2));
    expect(editor.model.getValue(), 'cdef');
    await system.send([
      {
        ...system.change(''),
        'deltaStart': -1,
        'deltaEnd': -1,
        'selectionBase': 2,
        'selectionExtent': 2,
      },
    ]);
    expect(editor.viewModel.selections, const [Selection(1, 3, 1, 3)]);
  });

  testInput('the system hears of a key before the next letter', 'tie', (
    tester,
    editor,
    system,
  ) async {
    // As a program for Vietnamese does it, without a pause between them.
    await pressKey(tester, 'End');
    for (final (backspaces, text) in [(1, 'ê'), (0, 'n'), (2, 'ến')]) {
      for (var i = 0; i < backspaces; i++) {
        await tester.sendKeyDownEvent(.backspace);
        await tester.sendKeyUpEvent(.backspace);
      }
      await system.type(text);
    }
    expect(editor.model.getValue(), 'tiến');
    expect(system.value.text, 'tiến');
  });

  testInput('a letter that was on its way is typed at the cursor', 'one\ntwo', (
    tester,
    editor,
    system,
  ) async {
    final change = system.change('a');
    await pressKey(tester, 'ArrowDown');
    await system.send([change]);
    expect(editor.model.getValue(), 'one\natwo');
    expect(system.value.text, 'atwo');
  });

  testInput('many changes of a program are sent once', 'one', (
    tester,
    editor,
    system,
  ) async {
    system.calls.clear();
    for (var i = 0; i < 100; i++) {
      editor.model.applyEdits([
        SingleEditOperation.insert(const Position(1, 1), 'x'),
      ]);
    }
    await tester.pump();
    expect(system.calls, ['TextInput.setEditingState']);
    expect(system.value.text, '${'x' * 100}one');
    expect(system.value.selection.extentOffset, 100);
    // What changes no text and no cursor is not told.
    editor.layout.setScrollPosition(.immediate, scrollTop: 100);
    await tester.pump();
    expect(system.calls, hasLength(1));
  });

  testInput('what changes is looked at once, and nothing else is', 'one', (
    tester,
    editor,
    system,
  ) async {
    int countMicrotasks(void Function() body) {
      var count = 0;
      runZoned(
        body,
        zoneSpecification: ZoneSpecification(
          scheduleMicrotask: (self, parent, zone, task) {
            count++;
            parent.scheduleMicrotask(zone, task);
          },
        ),
      );
      return count;
    }

    expect(
      countMicrotasks(() {
        for (var i = 0; i < 100; i++) {
          editor.model.applyEdits([
            SingleEditOperation.insert(const Position(1, 1), 'x'),
          ]);
        }
      }),
      1,
    );
    await tester.pump();
    expect(
      countMicrotasks(
        () => editor.layout.setScrollPosition(.immediate, scrollTop: 100),
      ),
      0,
    );
    await tester.pump();
  });

  testInput('the system hears of a cursor and of a text alone', 'one two', (
    tester,
    editor,
    system,
  ) async {
    editor.viewModel.setSelections('api', const [Selection(1, 1, 1, 4)]);
    await tester.idle();
    expect(system.value.selection.extentOffset, 3);
    // The cursor stays where it is.
    editor.model.applyEdits([
      SingleEditOperation.insert(const Position(1, 8), ' three'),
    ]);
    await tester.idle();
    expect(system.value.text, 'one two three');
    editor.viewModel.setSelections('api', const [Selection(1, 1, 1, 1)]);
    editor.model.setValue('other');
    await tester.idle();
    expect(system.value.text, 'other');
    // The cursor is at the begin already.
    editor.model.setValue('new');
    await tester.idle();
    expect(system.value.text, 'new');
  });

  testWidgets('what follows is dropped when typing takes the focus away', (
    tester,
  ) async {
    final editor = TestEditor('one');
    addTearDown(editor.dispose);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    final system = TestSystem(tester);
    await showInput(tester, editor);
    final listener = editor.model.onDidChangeContent.listen(
      (_) => FocusManager.instance
        ..primaryFocus?.unfocus()
        ..applyFocusChangesIfNeeded(),
    );
    addTearDown(listener.dispose);
    await system.send([system.change('a'), system.change('b')]);
    expect(system.isConnected, isFalse);
    expect(editor.model.getValue(), 'aone');
    await tester.pump(const Duration(seconds: 1));
  });

  testInput('the system gets nothing without the focus', 'one', (
    tester,
    editor,
    system,
  ) async {
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect(system.isConnected, isFalse);
    system.calls.clear();
    editor.viewModel.type('a', 'keyboard');
    await tester.pump();
    expect(system.calls, isEmpty);
  });

  testInput('the focus ends when the system closes the input', 'one', (
    tester,
    editor,
    system,
  ) async {
    await system.call('TextInputClient.onConnectionClosed');
    await tester.pump();
    expect(await pressKey(tester, 'ArrowRight'), isFalse);
  });

  testWidgets('a letter lays out one line and asks for one picture', (
    tester,
  ) async {
    final editor = TestEditor(List.filled(100, 'one two').join('\n'));
    addTearDown(editor.dispose);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    final system = TestSystem(tester);
    await showInput(
      tester,
      editor,
      child: Directionality(
        textDirection: .ltr,
        child: EditorViewport(
          view: editor.view,
          configuration: editor.configuration,
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);

    List<Object?> texts() => [
      for (var line = 1; line <= 20; line++)
        editor.view.lines.getLineText(line),
    ];
    final before = texts();
    expect(before.nonNulls, hasLength(greaterThan(10)));
    await system.type('a');
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump();
    final after = texts();
    expect(after.first, isNot(same(before.first)));
    for (final (i, text) in after.indexed.skip(1)) {
      expect(text, same(before[i]));
    }
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
