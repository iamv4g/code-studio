@TestOn('vm')
library;

import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/controller/edit_context/editor_input.dart';
import 'package:fonaco/src/editor/browser/controller/edit_context/system_text_input.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';
import 'package:fonaco/src/platform/immediate_frames.dart';

import '../../../../../../donaco/test/editor/test/common/test_text_model.dart';
import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';
import '../../../../support/test_input.dart';
import '../../../../support/test_page.dart';

/// Counts how often somebody asks where [child] is in the window.
class const _CountPlace({required super.child})
    extends SingleChildRenderObjectWidget {
  @override
  _CountedPlace createRenderObject(BuildContext context) => _CountedPlace();
}

class _CountedPlace extends RenderProxyBox {
  int count = 0;

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    count++;
    super.applyPaintTransform(child, transform);
  }
}

/// A page that tells what is typed and composed in it.
class _Page {
  void Function({required bool isCancelled})? onInput;
  void Function(String text)? onUpdate;
  void Function()? onEnd;

  IDisposable listen({
    required void Function({required bool isCancelled}) onInput,
    required void Function(String text) onUpdate,
    required void Function() onEnd,
  }) {
    if (this.onUpdate != null) {
      throw StateError('Somebody listens already.');
    }
    this.onInput = onInput;
    this.onUpdate = onUpdate;
    this.onEnd = onEnd;
    return toDisposable(() => this.onInput = this.onUpdate = this.onEnd = null);
  }
}

/// Counts how often a picture at once is asked for.
class _TestDrawer implements ImmediateFrameDrawer {
  @override
  bool isWanted = false;
  int askCount = 0;

  @override
  void ask() => askCount++;

  @override
  void noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Another text field of the application.
class _OtherField with TextInputClient {
  @override
  void noSuchMethod(Invocation invocation) {}
}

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

  testInput('a screen reader gets a page while it listens', 'one\ntwo', (
    tester,
    editor,
    system,
  ) async {
    final previous = operatingSystem;
    operatingSystem = .macintosh;
    addTearDown(() => operatingSystem = previous);
    void set(AccessibilitySupport support, [int size = 500]) =>
        editor.configuration.updateOptions(
          EditorOptions(
            accessibilitySupport: support,
            accessibilityPageSize: size,
          ),
        );
    expect(system.value.text, 'one');
    set(.enabled);
    await tester.pump();
    expect(system.value.text, 'one\ntwo');

    // It moves the cursor and selects.
    const cursor = TextRange.collapsed(5);
    const one = TextRange(start: 0, end: 1);
    await system.send([
      {
        ...system.change('', range: cursor, selected: one),
        'deltaStart': -1,
        'deltaEnd': -1,
      },
    ]);
    expect(editor.viewModel.selections, const [Selection(2, 2, 2, 3)]);

    set(.enabled, 1);
    await tester.pump();
    expect(system.value.text, 'two');
    set(.disabled);
    await tester.pump();
    expect(system.value.text, 'two');
    system.calls.clear();
    editor.configuration.updateOptions(EditorOptions(fontSize: 30));
    await tester.pump();
    expect(system.calls, isEmpty);
  });

  testInput('the system gets a change of a program after its key', 'one', (
    tester,
    editor,
    system,
  ) async {
    await system.compose('é');
    // No more of this key may come, which the system does not tell.
    final commit = system.commit();
    editor.model.applyEdits([
      SingleEditOperation.insert(const Position(1, 1), '-'),
    ]);
    await commit;
    await tester.pump();
    expect(editor.model.getValue(), '-éone');
    expect(system.value.text, '-éone');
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

  for (final (name, change) in [
    (
      'typed letter',
      (TestEditor editor, TestSystem system) => system.type('x'),
    ),
    (
      'change by a program',
      (TestEditor editor, TestSystem system) async => editor.model.applyEdits([
        SingleEditOperation.insert(const Position(1, 1), 'x'),
      ]),
    ),
  ]) {
    testWidgets('a text can be disposed of right after a $name', (
      tester,
    ) async {
      final editor = TestEditor('one');
      final system = TestSystem(tester);
      await showInput(tester, editor);
      await tester.idle();
      final done = change(editor, system);
      editor.dispose();
      await done;
      await tester.idle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('an input that goes leaves nothing in the text', (tester) async {
    final editor = TestEditor('one');
    addTearDown(editor.dispose);
    int count() => editor.model.getAllDecorations().length;
    final before = count();
    final system = TestSystem(tester);
    await showInput(tester, editor);
    await system.type('x');
    await tester.idle();
    expect(count(), greaterThan(before));
    await tester.pumpWidget(const SizedBox());
    await tester.idle();
    expect(count(), before);
  });

  testWidgets('a text can be gone when a picture is done', (tester) async {
    final editor = TestEditor('one', isShown: false);
    addTearDown(editor.dispose);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    final system = TestSystem(tester);
    await showInput(
      tester,
      editor,
      view: editor.view,
      child: EditorViewport(
        view: editor.view,
        configuration: editor.configuration,
      ),
    );
    final TestEditor(:viewModel) = editor;
    tester.binding.addPostFrameCallback((_) => editor.model.dispose());
    await system.type('x');
    await tester.pump();
    expect(viewModel.isDisposed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('what is composed for a text that is gone is left out', (
    tester,
  ) async {
    final editor = TestEditor('one');
    final next = createTextModel('next');
    addTearDown(next.dispose);
    addTearDown(editor.dispose);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    final system = TestSystem(tester);
    await showInput(tester, editor, commands: editor.editor);
    // The widget still has the view model of the first text.
    editor.editor.setText(next);
    await system.compose('a');
    await system.compose('ab');
    expect(editor.editor.isComposing, isFalse);
    expect(next.getValue(), 'next');
    expect(tester.takeException(), isNull);
    // A letter goes to the next text.
    await system.commit('ab');
    await system.type('c');
    expect(next.getValue(), 'cnext');
  });

  testInput('two spaces of macOS are a full stop', 'x', (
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
    expect(editor.model.getValue(), 'x. ');
    expect(system.value.text, 'x. ');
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
    final previous = operatingSystem;
    operatingSystem = .macintosh;
    addTearDown(() => operatingSystem = previous);
    await system.type('', range: const TextRange(start: 0, end: 2));
    expect(editor.model.getValue(), 'cdef');
    await system.send([
      {...system.unchanged(), 'selectionBase': 2, 'selectionExtent': 2},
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
    expect(system.value.selection.start, 0);
    expect(system.value.selection.end, 3);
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

  for (final (os, selection) in <(OperatingSystem, TextSelection)>[
    // An input method takes what is before the second offset for the word that is
    // typed.
    (.linux, const TextSelection(baseOffset: 7, extentOffset: 4)),
    (.macintosh, const TextSelection(baseOffset: 4, extentOffset: 7)),
    (.windows, const TextSelection(baseOffset: 4, extentOffset: 7)),
  ]) {
    testInput('the direction of a selection for ${os.name}', 'one two', (
      tester,
      editor,
      system,
    ) async {
      final previous = operatingSystem;
      operatingSystem = os;
      addTearDown(() => operatingSystem = previous);
      for (final it in const [Selection(1, 5, 1, 8), Selection(1, 8, 1, 5)]) {
        editor.viewModel.setSelections('api', const [Selection(1, 1, 1, 1)]);
        await tester.idle();
        editor.viewModel.setSelections('api', [it]);
        await tester.idle();
        expect(system.value.selection, selection);
      }
      await system.type('x');
      expect(editor.model.getValue(), 'one x');
    });

    testInput('only the system hears of it for ${os.name}', 'one two three', (
      tester,
      editor,
      system,
    ) async {
      final previous = operatingSystem;
      operatingSystem = os;
      addTearDown(() => operatingSystem = previous);
      for (final (from, to, longer) in [(5, 8, 9), (8, 5, 6)]) {
        final it = Selection(1, from, 1, to);
        editor.viewModel.setSelections('api', [it]);
        await tester.idle();
        expect(editor.viewModel.selections, [it]);
        // The system says that nothing has changed, in its own direction.
        final TextSelection(:baseOffset, :extentOffset) =
            system.value.selection;
        await system.send([
          {
            ...system.unchanged(),
            'selectionBase': baseOffset,
            'selectionExtent': extentOffset,
          },
        ]);
        await tester.idle();
        expect(editor.viewModel.selections, [it]);
        // The keys move the end that the user has moved.
        await pressKey(tester, 'ArrowRight', ['shift']);
        expect(editor.viewModel.selections, [Selection(1, from, 1, longer)]);
      }
      expect(editor.model.getValue(), 'one two three');
    });
  }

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

  testWidgets('the system hears nothing of a text that takes the focus away', (
    tester,
  ) async {
    final editor = TestEditor('one');
    addTearDown(editor.dispose);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    final system = TestSystem(tester);
    await showInput(tester, editor);
    var isFirst = true;
    final listener = editor.model.onDidChangeContent.listen((_) {
      if (isFirst) {
        isFirst = false;
        FocusManager.instance
          ..primaryFocus?.unfocus()
          ..applyFocusChangesIfNeeded();
        // So the text is not the one that the system has.
        editor.model.applyEdits([
          SingleEditOperation.insert(const Position(1, 1), '-'),
        ]);
      }
    });
    addTearDown(listener.dispose);
    await system.type('a');
    expect(tester.takeException(), isNull);
    expect(editor.model.getValue(), '-aone');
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

  testInput('only typed text asks for a picture at once', 'one', (
    tester,
    editor,
    system,
  ) async {
    final drawer = ImmediateFrames.drawer = _TestDrawer();
    ImmediateFrames.isEnabled = true;
    addTearDown(() {
      ImmediateFrames.isEnabled = false;
      ImmediateFrames.drawer = null;
    });
    await showInput(tester, editor);
    expect(drawer.isWanted, isTrue);
    await system.type('a');
    expect(drawer.askCount, 1);
    await system.type('\n');
    expect(drawer.askCount, 2);
    await tester.sendKeyEvent(.backspace);
    await tester.sendKeyEvent(.arrowLeft);
    await system.type('', range: const TextRange(start: 0, end: 1));
    expect(drawer.askCount, 2);
    await system.compose('b');
    await system.compose('bc');
    await system.commit('bc');
    expect(drawer.askCount, 2);
    await system.type('d');
    expect(drawer.askCount, 3);
    await tester.pumpWidget(const SizedBox());
    expect(drawer.isWanted, isFalse);
  });

  for (final hasSemantics in [true, false]) {
    group('in a browser ${hasSemantics ? 'with' : 'without'} semantics', () {
      late TestEditor editor;
      late TestSystem system;
      late _Page page;
      late TestPage document;

      /// The input of [editor], as in a browser but on the VM.
      SystemTextInput connect(WidgetTester tester) => SystemTextInput(
        editor.viewModel,
        TestCommands(editor),
        view: editor.view,
        viewId: tester.view.viewId,
        onClosed: () {},
        listenToInput: page.listen,
        page: document,
      );

      void testBrowser(
        String name,
        Future<void> Function(WidgetTester tester) body, {
        EditorOptions? options,
      }) => testWidgets(name, (tester) async {
        editor = TestEditor('one\ntwo', options: options, isShown: false);
        addTearDown(editor.dispose);
        system = TestSystem(tester);
        page = _Page();
        document = TestPage();
        tester.platformDispatcher.semanticsEnabledTestValue = hasSemantics;
        addTearDown(tester.platformDispatcher.clearSemanticsEnabledTestValue);
        await body(tester);
        await tester.pump(const Duration(seconds: 1));
        expect(page.onUpdate, isNull);
        expect(document.listeners, isEmpty);
        tester.platformDispatcher.clearSemanticsEnabledTestValue();
      });

      TextEditingValue at(int offset, String text) => TextEditingValue(
        text: text,
        selection: .collapsed(offset: offset),
      );

      testBrowser('letters come as the whole text', (tester) async {
        final input = connect(tester);
        expect(system.configuration, containsPair('enableDeltaModel', false));
        await tester.pump();
        system.calls.clear();
        await system.sendWhole(at(1, 'oone'));
        await system.sendWhole(at(2, 'ooone'));
        expect(editor.model.getValue(), 'ooone\ntwo');
        // A program puts a letter in front, of which the page hears at once.
        editor.model.applyEdits([
          SingleEditOperation.insert(const Position(1, 1), 'x'),
        ]);
        await tester.idle();
        expect(system.value.text, 'xooone');
        expect(system.calls, ['TextInput.setEditingState']);
        await system.sendWhole(at(4, 'xoooone'));
        expect(editor.model.getValue(), 'xoooone\ntwo');
        expect(system.calls, hasLength(1));
        input.dispose();
      });

      for (final support in <AccessibilitySupport>[.enabled, .disabled]) {
        testBrowser(
          'each cursor gets the letter that was selected, ${support.name}',
          (tester) async {
            final previous = operatingSystem;
            operatingSystem = .macintosh;
            addTearDown(() => operatingSystem = previous);
            final input = connect(tester);
            await tester.pump();
            // An input that the page has cancelled is none, and what follows is a
            // move. So is a move without an input.
            for (final (isCancelled, expected) in [
              (true, 'one\ntwo'),
              (null, 'one\ntwo'),
              (false, 'one\newo'),
            ]) {
              editor.viewModel.setSelections('test', const [
                Selection(1, 3, 1, 4),
                Selection(2, 1, 2, 2),
              ]);
              await tester.idle();
              final text = system.value.text;
              expect(text, support == .enabled ? 'one\ntwo' : 'one');
              if (isCancelled != null) {
                page.onInput!(isCancelled: isCancelled);
              }
              await system.sendWhole(at(3, text));
              expect(editor.model.getValue(), expected);
            }
            input.dispose();
          },
          options: EditorOptions(accessibilitySupport: support),
        );
      }

      testBrowser('the page says what is composed', (tester) async {
        final input = connect(tester);
        await tester.pump();
        system.calls.clear();
        expect(input.isComposing, isFalse);
        for (final (composed, text) in [('n', 'none'), ('ni', 'nione')]) {
          page.onUpdate!(composed);
          await system.sendWhole(at(composed.length, text));
          expect(input.isComposing, isTrue);
          expect(editor.model.getValue(), '$text\ntwo');
        }
        page.onEnd!();
        expect(input.isComposing, isFalse);
        page.onEnd!();
        await tester.pump();
        await system.sendWhole(at(3, 'niaone'));
        expect(input.isComposing, isFalse);
        expect(editor.model.getValue(), 'niaone\ntwo');
        expect(system.calls, isEmpty);
        input.dispose();
      });

      testBrowser('a composition ends with a new connection', (tester) async {
        final input = connect(tester);
        await tester.pump();
        page.onUpdate!('n');
        await system.sendWhole(at(1, 'none'));
        system.calls.clear();
        editor.viewModel.setSelections('test', const [Selection(2, 4, 2, 4)]);
        await tester.idle();
        expect(input.isComposing, isFalse);
        expect(system.calls, contains('TextInput.setClient'));
        expect(system.value, at(3, 'two'));
        await system.sendWhole(at(4, 'twox'));
        expect(input.isComposing, isFalse);
        expect(editor.model.getValue(), 'none\ntwox');
        input.dispose();
      });

      testBrowser('the field of the last connection keeps the focus', (
        tester,
      ) async {
        TestElement newField() =>
            document.focused = TestElement(document, '.flt-text-editing');
        final view = TestElement(document, 'flutter-view');
        final first = newField();
        final input = connect(tester);
        view.takeFocus();
        await tester.pump(Duration.zero);
        expect(document.focused, first);

        // A click ends a composition. It gives the focus to the field before, which
        // then goes.
        page.onUpdate!('n');
        await system.sendWhole(at(1, 'none'));
        final second = newField();
        editor.viewModel.setSelections('test', const [Selection(2, 4, 2, 4)]);
        await tester.idle();
        expect(document.listeners, hasLength(1));
        first.takeFocus();
        view.takeFocus();
        await tester.pump(Duration.zero);
        expect(document.focused, second);

        // Another text field of the application has the connection by then.
        view.takeFocus();
        final other = TextInput.attach(
          _OtherField(),
          TextInputConfiguration(viewId: tester.view.viewId),
        );
        await tester.pump(Duration.zero);
        expect(document.focused, view);
        other.close();
        input.dispose();
      });

      testBrowser('the field is told after each new connection', (
        tester,
      ) async {
        final content = editor.view.screenReaderContent;
        final ids = <int>[];
        content.onChanged = () => ids.add(content.inputId);
        final first = connect(tester);
        // The engine blurs the field before in a timer.
        expect(ids, isEmpty);
        await tester.pump(Duration.zero);
        expect(ids, hasLength(1));
        first.dispose();
        connect(tester).dispose();
        await tester.pump(Duration.zero);
        expect(ids, hasLength(1));
        final last = connect(tester);
        await tester.pump(Duration.zero);
        expect(ids, hasLength(2));
        expect(ids.last, greaterThan(ids.first));
        last.dispose();
      });

      testBrowser('letters come the same when the semantics go on or off', (
        tester,
      ) async {
        final input = connect(tester);
        await tester.pump();
        system.calls.clear();
        tester.platformDispatcher.semanticsEnabledTestValue = !hasSemantics;
        await tester.pump();
        await system.sendWhole(at(1, 'xone'));
        expect(editor.model.getValue(), 'xone\ntwo');
        expect(system.calls, isEmpty);
        input.dispose();
        final next = connect(tester);
        expect(system.configuration, containsPair('enableDeltaModel', false));
        await system.sendWhole(at(2, 'xxone'));
        expect(editor.model.getValue(), 'xxone\ntwo');
        next.dispose();
      });
    });
  }

  for (final os in OperatingSystem.values) {
    testInput('the semantics change nothing on ${os.name}', 'one', (
      tester,
      editor,
      system,
    ) async {
      final previous = operatingSystem;
      operatingSystem = os;
      addTearDown(() => operatingSystem = previous);
      await tester.pumpWidget(const SizedBox());
      tester.platformDispatcher.semanticsEnabledTestValue = true;
      addTearDown(tester.platformDispatcher.clearSemanticsEnabledTestValue);
      await showInput(tester, editor, view: editor.view);
      await tester.pump(Duration.zero);
      expect(system.configuration, containsPair('enableDeltaModel', true));
      expect(editor.view.screenReaderContent.inputId, 0);
      await system.sendWhole(
        const TextEditingValue(text: 'y', selection: .collapsed(offset: 1)),
      );
      expect(editor.model.getValue(), 'one');
      system.value = const TextEditingValue(
        text: 'one',
        selection: .collapsed(offset: 0),
      );
      await system.type('x');
      expect(editor.model.getValue(), 'xone');
      tester.platformDispatcher.clearSemanticsEnabledTestValue();
    });
  }

  group('composition', () {
    void testOn(
      OperatingSystem os,
      String name,
      String text,
      Future<void> Function(
        WidgetTester tester,
        TestEditor editor,
        TestSystem system,
      )
      body,
    ) => testInput('$name (${os.name})', text, (tester, editor, system) async {
      final previous = operatingSystem;
      operatingSystem = os;
      addTearDown(() => operatingSystem = previous);
      await body(tester, editor, system);
    });

    testInput('shows the text and tells the system nothing', 'one', (
      tester,
      editor,
      system,
    ) async {
      system.calls.clear();
      for (final text in ['t', 'ti', 'tí']) {
        await system.compose(text);
        expect(editor.model.getValue(), '${text}one');
      }
      await system.commit();
      await system.type(' ');
      expect(editor.model.getValue(), 'tí one');
      expect(system.calls, isEmpty);
    });

    for (final os in <OperatingSystem>[.macintosh, .linux]) {
      testOn(os, 'every key is for the input method', 'one', (
        tester,
        editor,
        system,
      ) async {
        // A key with Cmd is for the editor on macOS.
        final modifiers = ['winCtrl', if (os == .linux) 'ctrlCmd'];
        await system.compose('ti');
        for (final code in ['Backspace', 'ArrowLeft', 'Tab', 'KeyA']) {
          expect(await pressKey(tester, code), isFalse);
          for (final modifier in modifiers) {
            expect(await pressKey(tester, code, [modifier]), isFalse);
          }
        }
        expect(editor.model.getValue(), 'tione');
        expect(editor.viewModel.selections, const [Selection(1, 3, 1, 3)]);
        await system.commit();
        await pressKey(tester, 'Backspace');
        expect(editor.model.getValue(), 'tone');
      });
    }

    testOn(.macintosh, 'a key with Cmd is for the editor', 'one', (
      tester,
      editor,
      system,
    ) async {
      await system.compose('ti');
      expect(await pressKey(tester, 'ArrowRight', ['ctrlCmd']), isTrue);
      await tester.idle();
      expect(editor.viewModel.selections, const [Selection(1, 6, 1, 6)]);
      expect(system.value.composing, TextRange.empty);
      expect(system.calls, contains('TextInput.clearClient'));
      await system.compose('x');
      expect(editor.model.getValue(), 'tionex');
      expect(await pressKey(tester, 'KeyZ', ['ctrlCmd']), isTrue);
      await tester.idle();
      expect(editor.model.getValue(), 'tione');
      expect(system.value.composing, TextRange.empty);
      // One without a command is for the application, and ends nothing.
      await system.compose('x');
      expect(await pressKey(tester, 'KeyS', ['ctrlCmd']), isFalse);
      await system.compose('xy');
      expect(editor.model.getValue(), 'tionexy');
    });

    testOn(.windows, 'a key that comes was not wanted', 'one', (
      tester,
      editor,
      system,
    ) async {
      await system.compose('ti');
      await pressKey(tester, 'ArrowLeft');
      await tester.idle();
      expect(editor.viewModel.selections, const [Selection(1, 2, 1, 2)]);
      expect(system.value.composing, TextRange.empty);
      expect(system.calls, contains('TextInput.clearClient'));
      await system.type('x');
      expect(editor.model.getValue(), 'txione');
    });

    testOn(.macintosh, 'a key comes back that was not wanted', 'one', (
      tester,
      editor,
      system,
    ) async {
      await system.compose('ti');
      await pressKey(tester, 'ArrowRight');
      await system.commit();
      expect(editor.viewModel.selections, const [Selection(1, 3, 1, 3)]);
      await system.call('TextInputClient.performSelectors', ['moveRight:']);
      expect(editor.viewModel.selections, const [Selection(1, 4, 1, 4)]);
      expect(system.value.selection.baseOffset, 3);
      // Only once, and not for a key that has no command.
      await system.call('TextInputClient.performSelectors', ['moveRight:']);
      await system.compose('x');
      await pressKey(tester, 'ArrowRight');
      await system.call('TextInputClient.performSelectors', ['noop:']);
      expect(editor.viewModel.selections, const [Selection(1, 5, 1, 5)]);
    });

    testOn(.macintosh, 'a key comes back only as itself', 'one', (
      tester,
      editor,
      system,
    ) async {
      await system.compose('ti');
      await pressKey(tester, 'ArrowRight');
      // This one has no command.
      await pressKey(tester, 'KeyQ', ['winCtrl']);
      await system.commit();
      await system.call('TextInputClient.performSelectors', ['other:']);
      expect(editor.viewModel.selections, const [Selection(1, 3, 1, 3)]);
    });

    testOn(.linux, 'a key goes on after the text that it has ended', 'one', (
      tester,
      editor,
      system,
    ) async {
      await system.compose('ti');
      await pressKey(tester, 'ArrowRight');
      // Some input methods hide the text first.
      await system.send([
        system.change('', range: const TextRange(start: 0, end: 2)),
        system.unchanged(),
        system.change('ti'),
      ]);
      expect(editor.model.getValue(), 'tione');
      expect(editor.viewModel.selections, const [Selection(1, 3, 1, 3)]);
      await tester.idle();
      expect(editor.viewModel.selections, const [Selection(1, 4, 1, 4)]);
      expect(system.value.selection.baseOffset, 3);
    });

    testOn(.linux, 'a key of the clipboard goes on after the text too', 'one', (
      tester,
      editor,
      system,
    ) async {
      final clipboard = TestClipboard();
      await showInput(
        tester,
        editor,
        clipboard: clipboard,
        keyBindings: const [
          ...kTestKeyBindings,
          KeyBinding(ClipboardCommands.copy, [
            .new(.keyC, alt: true),
          ], weight: 0),
        ],
      );
      Future<void> pressWhileComposing(String code, String modifier) async {
        clipboard.writeCount = 0;
        await system.compose('x');
        expect(await pressKey(tester, code, [modifier]), isFalse);
        expect(clipboard.writeCount, 0);
        await system.commit();
        await tester.idle();
      }

      await pressWhileComposing('KeyC', 'ctrlCmd');
      expect((clipboard.writeCount, clipboard.content.text), (1, 'xone\n'));
      await pressWhileComposing('Insert', 'ctrlCmd');
      expect((clipboard.writeCount, clipboard.content.text), (1, 'xxone\n'));
      // Also one that the application has given.
      await pressWhileComposing('KeyC', 'alt');
      expect((clipboard.writeCount, clipboard.content.text), (1, 'xxxone\n'));
      clipboard.content = const ClipboardContent(text: 'yz');
      await pressWhileComposing('KeyV', 'ctrlCmd');
      expect(editor.model.getValue(), 'xxxxyzone');
      await pressWhileComposing('Insert', 'shift');
      expect(editor.model.getValue(), 'xxxxyzxyzone');
      await pressWhileComposing('Delete', 'shift');
      expect(
        (clipboard.content.text, editor.model.getValue()),
        ('xxxxyzxyzxone\n', ''),
      );
      await pressWhileComposing('KeyX', 'ctrlCmd');
      expect((clipboard.content.text, editor.model.getValue()), ('x\n', ''));
      // Without Shift it can have chosen from the list.
      await system.type('ab');
      editor.viewModel.setSelections('test', const [Selection(1, 1, 1, 1)]);
      await tester.idle();
      await system.compose('x');
      expect(await pressKey(tester, 'Delete'), isFalse);
      await system.commit();
      await tester.idle();
      expect(editor.model.getValue(), 'xab');
    });

    // Whether the module sends the key again, and when, is its own affair.
    testOn(.linux, 'a key that comes again counts once', 'one two', (
      tester,
      editor,
      system,
    ) async {
      Future<bool> press(LogicalKeyboardKey key) =>
          tester.sendKeyDownEvent(key, platform: 'linux');
      Future<bool> again(LogicalKeyboardKey key) =>
          tester.sendKeyRepeatEvent(key, platform: 'linux');
      Future<void> release(LogicalKeyboardKey key) =>
          tester.sendKeyUpEvent(key, platform: 'linux');
      void expectColumn(int column) => expect(editor.viewModel.selections, [
        Selection(1, column, 1, column),
      ]);

      // Before the editor has run it
      await system.compose('ti');
      expect(await press(.arrowRight), isFalse);
      await system.send([system.change('ti', range: system.value.composing)]);
      expect(await again(.arrowRight), isTrue);
      expectColumn(4);
      await tester.idle();
      expectColumn(4);
      // The key is held down.
      expect(await again(.arrowRight), isTrue);
      expectColumn(5);
      await release(.arrowRight);

      // After that
      await system.compose('x');
      expect(await press(.arrowRight), isFalse);
      await system.commit();
      expectColumn(7);
      expect(await again(.arrowRight), isTrue);
      expectColumn(7);
      expect(await again(.arrowRight), isTrue);
      expectColumn(8);
      await release(.arrowRight);

      // Held down the next time, it loses nothing.
      expect(await press(.arrowLeft), isTrue);
      expect(await again(.arrowLeft), isTrue);
      expectColumn(6);
      await release(.arrowLeft);

      // Never: it is a new one after it was let go, also when that was before the
      // text came.
      for (final isLetGoFirst in [false, true]) {
        await system.compose('x');
        expect(await press(.arrowLeft), isFalse);
        if (isLetGoFirst) {
          await release(.arrowLeft);
        }
        await system.commit();
        if (!isLetGoFirst) {
          await release(.arrowLeft);
        }
        final Selection(:startColumn) = editor.viewModel.selection;
        expect(await press(.arrowLeft), isTrue);
        expectColumn(startColumn - 1);
        expect(await again(.arrowLeft), isTrue);
        expectColumn(startColumn - 2);
        await release(.arrowLeft);
      }
    });

    testOn(.linux, 'a key comes again after others', 'one two', (
      tester,
      editor,
      system,
    ) async {
      Future<bool> press(LogicalKeyboardKey key) =>
          tester.sendKeyDownEvent(key, platform: 'linux');
      Future<void> release(LogicalKeyboardKey key) =>
          tester.sendKeyUpEvent(key, platform: 'linux');
      await press(.keyN);
      await system.compose('n');
      expect(await press(.arrowRight), isFalse);
      await system.commit();
      expect(editor.viewModel.selections, const [Selection(1, 3, 1, 3)]);
      await release(.keyN);
      expect(await press(.arrowLeft), isTrue);
      expect(editor.viewModel.selections, const [Selection(1, 2, 1, 2)]);
      expect(
        await tester.sendKeyRepeatEvent(.arrowRight, platform: 'linux'),
        isTrue,
      );
      expect(editor.viewModel.selections, const [Selection(1, 2, 1, 2)]);
      await release(.arrowLeft);
      await release(.arrowRight);
    });

    testOn(.linux, 'a key does not end the next one', 'one', (
      tester,
      editor,
      system,
    ) async {
      await system.compose('ti');
      await pressKey(tester, 'ArrowRight');
      await system.send([system.change('ti', range: system.value.composing)]);
      await system.compose('b');
      await tester.idle();
      await system.compose('bé');
      expect(editor.model.getValue(), 'tibéone');
      expect(editor.viewModel.selections, const [Selection(1, 5, 1, 5)]);
    });

    testWidgets('its end can dispose of the editor', (tester) async {
      final editor = TestEditor('one');
      final system = TestSystem(tester);
      await showInput(tester, editor);
      await system.compose('ti');
      await system.send([system.change('ti', range: system.value.composing)]);
      editor.dispose();
      await tester.idle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testInput('its end is no trouble for an editor that goes then', 'one', (
      tester,
      editor,
      system,
    ) async {
      // The system has to hear of what was typed at the second cursor.
      editor.viewModel.setSelections('test', const [
        Selection(1, 2, 1, 2),
        Selection(1, 1, 1, 1),
      ]);
      await tester.idle();
      await system.compose('ti');
      await pressKey(tester, 'ArrowRight');
      await system.send([system.change('ti', range: system.value.composing)]);
      final selections = editor.viewModel.selections;
      await tester.pumpWidget(const SizedBox());
      await tester.idle();
      expect(tester.takeException(), isNull);
      expect(editor.viewModel.selections, selections);
    });

    testWidgets('has its list beside the text of a view that comes later', (
      tester,
    ) async {
      final editor = TestEditor('one', isShown: false);
      addTearDown(editor.dispose);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      final system = TestSystem(tester);
      final child = EditorViewport(
        view: editor.view,
        configuration: editor.configuration,
      );
      final commands = TestCommands(editor);
      await showInput(tester, editor, commands: commands, child: child);
      expect(system.calls, isNot(contains('TextInput.setCaretRect')));
      await showInput(
        tester,
        editor,
        view: editor.view,
        commands: commands,
        child: child,
      );
      await tester.pump();
      expect(system.calls, contains('TextInput.setCaretRect'));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testOn(.linux, 'a key goes on that has ended it', 'one', (
      tester,
      editor,
      system,
    ) async {
      await system.compose('ti');
      await pressKey(tester, 'ArrowRight');
      expect(editor.viewModel.selections, const [Selection(1, 3, 1, 3)]);
      await system.commit();
      expect(editor.viewModel.selections, const [Selection(1, 4, 1, 4)]);
      // It moved in the list of the input method.
      await system.compose('ti');
      await pressKey(tester, 'ArrowRight');
      await system.compose('tí');
      expect(editor.model.getValue(), 'tiotíne');
      expect(editor.viewModel.selections, const [Selection(1, 6, 1, 6)]);
      await system.compose('');
      await system.commit();
      // These may have been for the input method.
      for (final code in ['Backspace', 'Escape', 'Tab']) {
        await system.compose('x');
        await pressKey(tester, code);
        await system.commit();
      }
      expect(editor.model.getValue(), 'tioxxxne');
    });

    testOn(.linux, 'a key that has begun the next one too is over', 'one', (
      tester,
      editor,
      system,
    ) async {
      await system.compose('ti');
      await pressKey(tester, 'ArrowRight');
      await system.send([system.change('ti', range: system.value.composing)]);
      await system.compose('b');
      await tester.idle();
      await system.commit();
      expect(editor.model.getValue(), 'tibone');
      expect(editor.viewModel.selections, const [Selection(1, 4, 1, 4)]);
    });

    testInput('one ends and the next begins with the same key', 'one two', (
      tester,
      editor,
      system,
    ) async {
      // The system has to hear of what was typed at the second cursor.
      editor.viewModel.setSelections('test', const [
        Selection(1, 4, 1, 4),
        Selection(1, 1, 1, 1),
      ]);
      await tester.idle();
      await system.compose('한');
      system.calls.clear();
      await system.send([system.change('한', range: system.value.composing)]);
      await system.compose('ㄱ');
      expect(system.calls, isEmpty);
      expect(editor.model.getValue(), '한ㄱone한ㄱ two');
    });

    testOn(.linux, 'the engine moves by itself with Home and End', 'one two', (
      tester,
      editor,
      system,
    ) async {
      Future<void> move(int offset) {
        final old = system.value;
        system.value = old.copyWith(selection: .collapsed(offset: offset));
        return system.send([
          {
            'oldText': old.text,
            'deltaText': old.text,
            'deltaStart': old.selection.start,
            'deltaEnd': old.selection.end,
            'selectionBase': offset,
            'selectionExtent': offset,
            'composingBase': -1,
            'composingExtent': -1,
          },
        ]);
      }

      await system.compose('x');
      await pressKey(tester, 'End');
      await system.commit();
      await move(8);
      expect(editor.model.getValue(), 'xone two');
      expect(editor.viewModel.selections, const [Selection(1, 9, 1, 9)]);
      // With a key that has no command here
      await move(0);
      expect(editor.model.getValue(), 'xone two');
      expect(system.value.selection.baseOffset, 8);
      await system.type('x');
      expect(editor.model.getValue(), 'xone twox');
    });

    testWidgets('ends for good when the application takes the focus then', (
      tester,
    ) async {
      final editor = TestEditor('one two');
      addTearDown(editor.dispose);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      final system = TestSystem(tester);
      await showInput(tester, editor, commands: _LeavingCommands(editor));
      await system.compose('ti');
      editor.viewModel.setSelections('mouse', const [Selection(1, 6, 1, 6)]);
      await tester.idle();
      expect(system.isConnected, isFalse);
    });

    testInput('ends when the cursor goes away', 'one two', (
      tester,
      editor,
      system,
    ) async {
      await system.compose('ti');
      system.calls.clear();
      editor.viewModel.setSelections('mouse', const [Selection(1, 6, 1, 6)]);
      await tester.idle();
      // Hiding stops the input method on Linux.
      expect(system.calls.take(4), [
        'TextInput.clearClient',
        'TextInput.hide',
        'TextInput.setClient',
        'TextInput.setEditingState',
      ]);
      expect(
        system.value,
        const TextEditingValue(
          text: 'tione two',
          selection: .collapsed(offset: 5),
        ),
      );
      await system.type('!');
      expect(editor.model.getValue(), 'tione! two');
    });

    testInput('ends when the widget goes, and then others may change', 'one', (
      tester,
      editor,
      system,
    ) async {
      await system.compose('ti');
      late StateSetter setState;
      var count = 0;
      Widget page({required bool hasInput}) => Directionality(
        textDirection: .ltr,
        child: Column(
          children: [
            StatefulBuilder(
              builder: (_, setter) {
                setState = setter;
                return Text('$count');
              },
            ),
            if (hasInput)
              EditorInput(
                editor: TestCommandEditor(editor),
                viewModel: editor.viewModel,
                commands: TestCommands(editor),
                view: null,
                keyBindings: kTestKeyBindings,
                autofocus: true,
                child: const SizedBox(),
              ),
          ],
        ),
      );
      await tester.pumpWidget(page(hasInput: true));
      await tester.pump();
      await system.compose('ti');
      final listener = editor.model.onDidChangeDecorations.listen(
        (_) => setState(() => count++),
      );
      addTearDown(listener.dispose);
      await tester.pumpWidget(page(hasInput: false));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(count, isPositive);
      expect(
        editor.model.getAllDecorations().where(
          (it) => it.options.inlineClassName == kCompositionClassName,
        ),
        isEmpty,
      );
      expect(system.isConnected, isFalse);
    });

    testWidgets('ends with an editor that is gone', (tester) async {
      final editor = TestEditor('one');
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      final system = TestSystem(tester);
      await tester.pumpWidget(
        TestOwner(
          // In the same frame, after the widget of the input
          onDispose: editor.dispose,
          child: EditorInput(
            editor: TestCommandEditor(editor),
            viewModel: editor.viewModel,
            commands: TestCommands(editor),
            view: null,
            keyBindings: kTestKeyBindings,
            autofocus: true,
            child: const SizedBox(),
          ),
        ),
      );
      await tester.pump();
      await system.compose('ti');
      expect(editor.model.getValue(), 'tione');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });

    testInput('of several changes at once stops with the first', 'one', (
      tester,
      editor,
      system,
    ) async {
      editor.configuration.updateOptions(EditorOptions(readOnly: true));
      final first = system.change(
        't',
        composing: const TextRange(start: 0, end: 1),
      );
      final second = system.change(
        'ti',
        range: const TextRange(start: 0, end: 1),
        composing: const TextRange(start: 0, end: 2),
      );
      system.calls.clear();
      await system.send([first, second]);
      expect(editor.model.getValue(), 'one');
      expect(system.value.text, 'one');
      expect(system.calls.where((it) => it == 'TextInput.setClient').length, 1);
    });

    testWidgets('has its list beside the text', (tester) async {
      final previous = operatingSystem;
      operatingSystem = .macintosh;
      addTearDown(() => operatingSystem = previous);
      final editor = TestEditor(
        List.filled(100, 'x' * 100).join('\n'),
        isShown: false,
      );
      addTearDown(editor.dispose);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      final system = TestSystem(tester);
      await showInput(
        tester,
        editor,
        view: editor.view,
        child: _CountPlace(
          child: Padding(
            padding: const EdgeInsets.only(left: 30, top: 50),
            child: EditorViewport(
              view: editor.view,
              configuration: editor.configuration,
            ),
          ),
        ),
      );
      Rect rectOf(String method) {
        final {
          'x': num x,
          'y': num y,
          'width': num width,
          'height': num height,
        } = system.arguments['TextInput.$method']! as Map;
        return Rect.fromLTWH(
          x.toDouble(),
          y.toDouble(),
          width.toDouble(),
          height.toDouble(),
        );
      }

      final left = editor.configuration.options
          .get(.layoutInfo)
          .contentLeft
          .toDouble();
      final {'transform': List<dynamic> transform} =
          system.arguments['TextInput.setEditableSizeAndTransform']! as Map;
      expect((transform[12], transform[13]), (30, 50));
      expect(rectOf('setCaretRect'), Rect.fromLTWH(left, 0, 0, 24));

      editor.viewModel.setSelections('api', const [Selection(3, 3, 3, 3)]);
      await tester.pump();
      expect(rectOf('setCaretRect'), Rect.fromLTWH(left + 24, 48, 0, 24));
      await system.compose('ti');
      await tester.pump();
      // At the begin of the text that is composed
      expect(rectOf('setCaretRect'), Rect.fromLTWH(left + 24, 48, 0, 24));
      expect(rectOf('setMarkedTextRect'), Rect.fromLTWH(left + 24, 48, 24, 24));
      editor.layout.setScrollPosition(.immediate, scrollTop: 10);
      await tester.pump();
      expect(rectOf('setMarkedTextRect'), Rect.fromLTWH(left + 24, 38, 24, 24));
      editor.layout.setScrollPosition(.immediate, scrollLeft: 12);
      await tester.pump();
      expect(rectOf('setMarkedTextRect'), Rect.fromLTWH(left + 12, 38, 24, 24));
      editor.layout.setScrollPosition(.immediate, scrollLeft: 0);
      // The engine for Linux adds the width.
      operatingSystem = .linux;
      await tester.pump();
      expect(rectOf('setMarkedTextRect'), Rect.fromLTWH(left + 24, 38, 0, 24));
      operatingSystem = .macintosh;

      // On the last line of a text that is wrapped
      await system.commit();
      editor.layout.setScrollPosition(.immediate, scrollTop: 0);
      editor.configuration.updateOptions(
        EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 10),
      );
      await system.compose('x' * 12);
      await tester.pump();
      final marked = rectOf('setMarkedTextRect');
      expect(marked.left, left);
      expect(marked.top, greaterThan(48));
      expect(marked.width, isPositive);
      expect(rectOf('setCaretRect').topLeft, marked.topLeft);

      // Such a line is indented like the first one.
      await system.commit();
      editor.model.setValue('    ');
      editor.viewModel.setSelections('api', const [Selection(1, 5, 1, 5)]);
      await tester.pump();
      await system.compose('x' * 12);
      await tester.pump();
      expect(rectOf('setMarkedTextRect').left, left + 4 * 12);

      // It is looked at once for a picture, however much has changed.
      final place = tester.renderObject<_CountedPlace>(find.byType(_CountPlace))
        ..count = 0;
      for (var top = 1.0; top < 10; top++) {
        editor.layout.setScrollPosition(.immediate, scrollTop: top);
      }
      await tester.pump();
      expect(place.count, 1);

      // Nothing is sent when nothing moves.
      system.calls.clear();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(system.calls, isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      // The semantics ask for the place of the field too.
    }, semanticsEnabled: false);
  });
}

/// Takes the focus away when a composition ends.
class _LeavingCommands(super.editor) extends TestCommands {
  @override
  void endComposition() {
    super.endComposition();
    FocusManager.instance.primaryFocus?.unfocus();
  }
}
