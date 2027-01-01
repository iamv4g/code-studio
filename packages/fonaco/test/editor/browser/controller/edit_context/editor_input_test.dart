@TestOn('vm')
library;

import 'dart:async';
import 'dart:ui' show KeyData, KeyEventType;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/core_commands.dart';
import 'package:donaco/src/editor/common/view_model_event_dispatcher.dart';
import 'package:donaco/view.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/controller/edit_context/editor_input.dart';
import 'package:fonaco/src/editor/browser/controller/edit_context/system_clipboard.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';

import '../../../../../../donaco/test/editor/test/browser/view_model/test_view_model.dart';
import '../../../../../../donaco/test/editor/test/common/test_text_model.dart';
import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';
import '../../../../support/test_input.dart';
import '../../../../support/test_system.dart';

class _Command(final FutureOr<void> Function() _run)
    extends SimpleEditorCommand {
  this : super('test');

  @override
  FutureOr<void> run(ICommandEditor editor, void arguments, String source) =>
      _run();
}

/// An editor whose view model is not let go when somebody disposes of its text, as
/// it can happen to who does without [CodeEditor].
class _EditorWithLostText(super.text) extends TestEditor {
  final lost = createTextModel('lost');

  @override
  late final ViewModel viewModel = createTestViewModel(
    lost,
    configuration,
    languageConfigurationService: editor.services.languageConfigurations,
    themeService: editor.services.themes,
  );
}

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  late List<bool> focus;

  setUp(() {
    editor = TestEditor('one two\nthree');
    focus = [];
    final listener = editor.viewModel.onEvent.listen((event) {
      if (event case FocusChangedEvent(:final hasFocus)) {
        focus.add(hasFocus);
      }
    });
    addTearDown(listener.dispose);
    addTearDown(() => editor.dispose());
  });

  Widget input({
    List<KeyBinding> keyBindings = kTestKeyBindings,
    FocusOnKeyEventCallback? onKeyEvent,
    ValueChanged<KeyPress?>? onPendingKeys,
    FocusNode? focusNode,
    bool autofocus = true,
    TestEditor? of,
    ICommandDelegate? commands,
    IEditorClipboard? clipboard,
    Widget child = const SizedBox(),
    Key? key,
  }) => EditorInput(
    key: key,
    editor: TestCommandEditor(
      of ?? editor,
      clipboard: clipboard,
      commands: commands,
    ),
    viewModel: (of ?? editor).viewModel,
    commands: commands ?? TestCommands(of ?? editor),
    view: null,
    keyBindings: keyBindings,
    onKeyEvent: onKeyEvent,
    onPendingKeys: onPendingKeys,
    focusNode: focusNode,
    autofocus: autofocus,
    child: child,
  );

  Future<void> show(WidgetTester tester, Widget widget) async {
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      // The editor ends after the check for timers, and one runs for a moment after a
      // move of the cursor.
      await tester.pump(const Duration(milliseconds: 100));
    });
    await tester.pumpWidget(Directionality(textDirection: .ltr, child: widget));
    await tester.pump();
  }

  testWidgets('a key moves the cursor and changes the text', (tester) async {
    await show(tester, input());
    expect(await pressKey(tester, 'ArrowRight'), isTrue);
    expect(editor.viewModel.selections, const [Selection(1, 2, 1, 2)]);
    expect(await pressKey(tester, 'ArrowDown', ['shift']), isTrue);
    expect(editor.viewModel.selections, const [Selection(1, 2, 2, 2)]);
    expect(await pressKey(tester, 'Backspace'), isTrue);
    expect(editor.model.getValue(), 'ohree');
    expect(await pressKey(tester, 'KeyZ', ['ctrlCmd']), isTrue);
    expect(editor.model.getValue(), 'one two\nthree');
    await tester.pump(const Duration(seconds: 1));
  });

  group('the clipboard', () {
    testWidgets('gets a copy and a cut, and is pasted', (tester) async {
      final clipboard = TestClipboard();
      await show(tester, input(clipboard: clipboard));
      editor.viewModel.setSelections('test', const [Selection(1, 1, 1, 4)]);
      expect(await pressKey(tester, 'KeyC', ['ctrlCmd']), isTrue);
      expect(clipboard.content.text, 'one');
      expect(editor.model.getValue(), 'one two\nthree');
      expect(await pressKey(tester, 'KeyX', ['ctrlCmd']), isTrue);
      expect(editor.model.getValue(), ' two\nthree');
      await pressKey(tester, 'End', ['ctrlCmd']);
      expect(await pressKey(tester, 'KeyV', ['ctrlCmd']), isTrue);
      await tester.idle();
      expect(editor.model.getValue(), ' two\nthreeone');
      await pressKey(tester, 'KeyZ', ['ctrlCmd']);
      expect(editor.model.getValue(), ' two\nthree');
      await tester.pump(const Duration(seconds: 1));
    });

    group('on Windows with keys that have no scan code', () {
      const control = 0x200000100;
      const backspace = 0x100000008;
      const keyA = 0x61;
      const keyS = 0x73;
      const keyV = 0x76;

      setUp(() => operatingSystem = .windows);
      tearDown(() => operatingSystem = .linux);

      /// What the engine for Windows tells of a key without a scan code: the same
      /// place for each.
      Future<void> send(
        WidgetTester tester,
        KeyEventType type,
        int logical, {
        String? character,
        bool synthesized = false,
        int physical = 0x1600000000,
      }) async {
        tester.binding.platformDispatcher.onKeyData!(
          KeyData(
            timeStamp: .zero,
            type: type,
            physical: physical,
            logical: logical,
            character: character,
            synthesized: synthesized,
          ),
        );
        if (synthesized) {
          return;
        }
        // The engine sends each key a second time in its old form, and Flutter
        // waits for that.
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          SystemChannels.keyEvent.name,
          SystemChannels.keyEvent.codec.encodeMessage({
            'type': type == .up ? 'keyup' : 'keydown',
            'keymap': 'windows',
            'keyCode': 0,
            'scanCode': 0,
            'characterCodePoint': 0,
            'modifiers': 0,
          }),
          (_) {},
        );
      }

      Future<void> sendBackspace(WidgetTester tester) async {
        await send(tester, .down, backspace);
        await send(tester, .up, backspace);
      }

      /// What was recorded of UniKey, which types over the clipboard: Windows lets
      /// Ctrl go only behind the V.
      Future<void> sendPaste(WidgetTester tester) async {
        await send(tester, .down, control);
        await send(tester, .up, control, synthesized: true);
        await send(tester, .down, keyV);
        await send(tester, .up, keyV);
        await send(tester, .down, control, synthesized: true);
        await send(tester, .up, control, synthesized: true);
        await tester.idle();
      }

      testWidgets('is pasted, as UniKey does for each letter', (tester) async {
        final clipboard = TestClipboard();
        await show(tester, input(clipboard: clipboard));
        editor.viewModel.setSelections('test', const [Selection(1, 8, 1, 8)]);
        for (final (letters, text) in const [
          ('á', 'one twá'),
          ('à', 'one twà'),
          ('ả', 'one twả'),
          ('ã', 'one twã'),
        ]) {
          clipboard.content = ClipboardContent(text: letters);
          // It comes right behind the Ctrl of the letter before, and is no
          // Backspace with Ctrl, which deletes a word.
          await sendBackspace(tester);
          await sendPaste(tester);
          expect(editor.model.getValue(), '$text\nthree');
        }
        await tester.pump(const Duration(seconds: 1));
      });

      testWidgets('is not pasted once Ctrl is let go', (tester) async {
        final clipboard = TestClipboard()
          ..content = const ClipboardContent(text: 'x');
        await show(tester, input(clipboard: clipboard));
        // The engine tells of it as it does when V takes the place.
        await send(tester, .down, control);
        await send(tester, .up, control, synthesized: true);
        await send(tester, .down, keyV, character: 'v');
        await send(tester, .up, keyV);
        await tester.idle();
        expect(editor.model.getValue(), 'one two\nthree');
      });

      for (final (name, other) in [
        ('Alt', 0x200000104),
        // The engine has no name for it.
        ('Shift', 0x1600000000),
      ]) {
        testWidgets('is no command while $name is held too', (tester) async {
          await show(tester, input());
          await send(tester, .down, other);
          await send(tester, .up, other, synthesized: true);
          await send(tester, .down, control);
          await send(tester, .up, control, synthesized: true);
          for (var i = 0; i < 2; i++) {
            await send(tester, .down, 0x78);
            await send(tester, .up, 0x78);
            await send(tester, .down, control, synthesized: true);
            await send(tester, .up, control, synthesized: true);
          }
          await tester.idle();
          // Ctrl+X would cut the line.
          expect(editor.model.getValue(), 'one two\nthree');
        });
      }

      testWidgets('is no command when Alt was pressed elsewhere', (
        tester,
      ) async {
        final node = FocusNode();
        addTearDown(node.dispose);
        await show(tester, input(autofocus: false, focusNode: node));
        const alt = 0x200000104;
        await send(tester, .down, alt);
        node.requestFocus();
        await tester.pump();
        await send(tester, .up, alt, synthesized: true);
        await send(tester, .down, control);
        await send(tester, .up, control, synthesized: true);
        await send(tester, .down, 0x78);
        await send(tester, .up, 0x78);
        await tester.idle();
        expect(editor.model.getValue(), 'one two\nthree');
      });

      testWidgets('is pasted also once the engine knows Alt', (tester) async {
        final clipboard = TestClipboard()
          ..content = const ClipboardContent(text: 'x');
        await show(tester, input(clipboard: clipboard));
        const alt = 0x200000104;
        for (final text in ['x', 'xx']) {
          await send(tester, .down, control);
          await send(tester, .up, alt, synthesized: true);
          await send(tester, .down, control, synthesized: true);
          await send(tester, .up, alt, synthesized: true);
          await send(tester, .down, keyV);
          await send(tester, .up, alt, synthesized: true);
          await tester.idle();
          expect(editor.model.getValue(), '${text}one two\nthree');
        }
        await tester.pump(const Duration(seconds: 1));
      });

      testWidgets('is a command of a widget inside too', (tester) async {
        final node = FocusNode();
        addTearDown(node.dispose);
        var count = 0;
        await show(
          tester,
          input(
            autofocus: false,
            keyBindings: [
              KeyBinding(
                _Command(() {
                  count++;
                }),
                const [KeyPress(.keyV, ctrlCmd: true)],
                weight: 0,
                whileInWidget: true,
              ),
            ],
            child: Focus(
              focusNode: node,
              autofocus: true,
              child: const SizedBox(),
            ),
          ),
        );
        await sendPaste(tester);
        expect(count, 1);
      });

      testWidgets('has the other commands too', (tester) async {
        final clipboard = TestClipboard()
          ..content = const ClipboardContent(text: 'x');
        await show(tester, input(clipboard: clipboard));
        await send(tester, .down, control);
        await send(tester, .up, control, synthesized: true);
        await send(tester, .down, keyA);
        expect(editor.viewModel.selections, const [Selection(1, 1, 2, 6)]);
        await send(tester, .up, keyA);
        // Any key between ends it.
        await send(tester, .down, control);
        await send(tester, .up, control, synthesized: true);
        await send(tester, .down, keyS, character: 's', physical: 0x70016);
        await send(tester, .up, keyS, physical: 0x70016);
        await send(tester, .down, keyV);
        await send(tester, .up, keyV);
        await tester.idle();
        expect(editor.model.getValue(), 'one two\nthree');
      });
    });

    testWidgets('pastes a line above the one of the cursor', (tester) async {
      final clipboard = TestClipboard();
      await show(tester, input(clipboard: clipboard));
      await pressKey(tester, 'KeyC', ['ctrlCmd']);
      expect(clipboard.content.text, 'one two\n');
      editor.viewModel.setSelections('test', const [Selection(2, 3, 2, 3)]);
      await pressKey(tester, 'KeyV', ['ctrlCmd']);
      await tester.idle();
      expect(editor.model.getValue(), 'one two\none two\nthree');
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('keeps what it has when nothing is copied', (tester) async {
      editor.configuration.updateOptions(
        EditorOptions(emptySelectionClipboard: false),
      );
      final clipboard = TestClipboard();
      final commands = TestCommands(editor);
      await show(tester, input(clipboard: clipboard));
      for (final key in ['KeyC', 'KeyX']) {
        expect(await pressKey(tester, key, ['ctrlCmd']), isTrue);
      }
      expect(clipboard.writeCount, 0);
      expect(editor.model.getValue(), 'one two\nthree');
      // A cut of nothing ends the step for undo all the same.
      commands.type('a');
      await pressKey(tester, 'KeyX', ['ctrlCmd']);
      commands.type('b');
      await pressKey(tester, 'KeyZ', ['ctrlCmd']);
      expect(editor.model.getValue(), 'aone two\nthree');
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('leaves its keys to a command with a greater weight', (
      tester,
    ) async {
      var count = 0;
      final clipboard = TestClipboard();
      Future<void> copyWithOther(int weight) async {
        await show(
          tester,
          input(
            clipboard: clipboard,
            keyBindings: [
              ...kTestKeyBindings,
              KeyBinding(_Command(() => count++), const [
                KeyPress(.keyC, ctrlCmd: true),
              ], weight: weight),
            ],
          ),
        );
        await pressKey(tester, 'KeyC', ['ctrlCmd']);
      }

      await copyWithOther(KeyBindingWeight.editorContrib - 1);
      expect((count, clipboard.writeCount), (0, 1));
      await copyWithOther(KeyBindingWeight.editorContrib + 1);
      expect((count, clipboard.writeCount), (1, 1));
    });

    testWidgets('has no keys in a list without them', (tester) async {
      final clipboard = TestClipboard();
      await show(tester, input(clipboard: clipboard, keyBindings: const []));
      await pressKey(tester, 'KeyC', ['ctrlCmd']);
      expect(clipboard.writeCount, 0);
    });

    testWidgets('that answers late is pasted where it was asked for', (
      tester,
    ) async {
      final ready = Completer<void>();
      final clipboard = TestClipboard()
        ..content = const ClipboardContent(text: 'x')
        ..ready = ready.future;
      final other = TestEditor('other');
      addTearDown(other.dispose);
      await show(tester, input(clipboard: clipboard));
      await pressKey(tester, 'KeyV', ['ctrlCmd']);
      await show(tester, input(of: other, clipboard: clipboard));
      ready.complete();
      await tester.idle();
      expect(editor.model.getValue(), 'xone two\nthree');
      expect(other.model.getValue(), 'other');

      // Without the widget
      final later = Completer<void>();
      clipboard.ready = later.future;
      await pressKey(tester, 'KeyV', ['ctrlCmd']);
      await show(tester, const SizedBox());
      later.complete();
      await tester.idle();
      expect(other.model.getValue(), 'xother');
      expect(tester.takeException(), isNull);
      // The change has begun a timer of the text.
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('that answers when the editor is disposed of does nothing', (
      tester,
    ) async {
      final errors = <Object>[];
      final previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
      final ready = Completer<void>();
      final clipboard = TestClipboard()
        ..content = const ClipboardContent(text: 'x')
        ..ready = ready.future;
      final other = TestEditor('other');
      await show(tester, input(of: other, clipboard: clipboard));
      await pressKey(tester, 'KeyV', ['ctrlCmd']);
      other.dispose();
      ready.complete();
      await tester.idle();
      expect(errors, isEmpty);
      expect(tester.takeException(), isNull);
      await show(tester, const SizedBox());
    });

    testWidgets('does not hold up a cut, and is reported when it fails', (
      tester,
    ) async {
      final errors = <Object>[];
      final previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
      final written = Completer<void>();
      final clipboard = TestClipboard()..written = written.future;
      await show(tester, input(clipboard: clipboard));
      await pressKey(tester, 'KeyX', ['ctrlCmd']);
      expect(clipboard.content.text, 'one two\n');
      expect(editor.model.getValue(), 'three');
      expect(errors, isEmpty);
      written.completeError(StateError('no clipboard'));
      await tester.idle();
      expect(errors, [isStateError]);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('is used at once on macOS while a word is composed', (
      tester,
    ) async {
      operatingSystem = .macintosh;
      addTearDown(() => operatingSystem = .linux);
      final clipboard = TestClipboard();
      final system = TestSystem(tester);
      await show(tester, input(clipboard: clipboard));
      await tester.idle();
      await system.compose('ti');
      // To copy leaves the word open.
      expect(await pressKey(tester, 'KeyC', ['ctrlCmd']), isTrue);
      expect(clipboard.content.text, 'tione two\n');
      await system.compose('tí');
      expect(editor.model.getValue(), 'tíone two\nthree');
      clipboard.content = const ClipboardContent(text: '-');
      expect(await pressKey(tester, 'KeyV', ['ctrlCmd']), isTrue);
      await tester.idle();
      expect(editor.model.getValue(), 'tí-one two\nthree');
      expect(system.value.composing, TextRange.empty);
      await system.compose('x');
      expect(editor.model.getValue(), 'tí-xone two\nthree');
      expect(await pressKey(tester, 'KeyX', ['ctrlCmd']), isTrue);
      await tester.idle();
      expect(clipboard.content.text, 'tí-xone two\n');
      expect(editor.model.getValue(), 'three');
      expect(system.value.composing, TextRange.empty);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('that fails is reported', (tester) async {
      final errors = <Object>[];
      final previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
      final clipboard = TestClipboard()
        ..ready = Future.error(StateError('no clipboard'))
        ..ready.ignore();
      await show(tester, input(clipboard: clipboard));
      expect(await pressKey(tester, 'KeyV', ['ctrlCmd']), isTrue);
      await tester.idle();
      expect(errors, [isStateError]);
      expect(editor.model.getValue(), 'one two\nthree');
    });

    testWidgets('of the system has only text', (tester) async {
      Object? text = 'text of another program';
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        switch (call.method) {
          case 'Clipboard.setData':
            text = (call.arguments as Map)['text'];
          case 'Clipboard.getData':
            return text == null ? null : {'text': text};
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      expect((await systemClipboard.read()).text, text);
      await show(tester, input(clipboard: systemClipboard));
      await pressKey(tester, 'KeyC', ['ctrlCmd']);
      expect(text, 'one two\n');
      final content = await systemClipboard.read();
      expect(content.metadata!.isFromEmptySelection, isTrue);
      text = null;
      expect((await systemClipboard.read()).textToPaste, '');
    });
  });

  testWidgets('a key that is held down goes on', (tester) async {
    await show(tester, input());
    await tester.sendKeyDownEvent(.arrowRight);
    await tester.sendKeyRepeatEvent(.arrowRight);
    await tester.sendKeyRepeatEvent(.arrowRight);
    await tester.sendKeyUpEvent(.arrowRight);
    expect(editor.viewModel.selections, const [Selection(1, 4, 1, 4)]);
  });

  testWidgets('a key that only moves asks for one picture', (tester) async {
    await show(
      tester,
      input(
        child: EditorViewport(
          view: editor.view,
          configuration: editor.configuration,
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
    // Nothing is there to delete.
    await pressKey(tester, 'Backspace');
    expect(tester.binding.hasScheduledFrame, isFalse);
    await pressKey(tester, 'ArrowRight');
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  group('without a command', () {
    /// What the application has seen of the keys.
    late List<LogicalKeyboardKey> seen;

    Future<void> showInApplication(WidgetTester tester, Widget widget) {
      seen = [];
      return show(
        tester,
        Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent) {
              seen.add(event.logicalKey);
            }
            return .ignored;
          },
          child: widget,
        ),
      );
    }

    testWidgets('a key goes to the application', (tester) async {
      await showInApplication(tester, input());
      expect(await tester.sendKeyEvent(.f5), isFalse);
      expect(await tester.sendKeyEvent(.escape), isFalse);
      expect(seen, <LogicalKeyboardKey>[.f5, .escape]);
    });

    testWidgets('a key that types goes to the system alone', (tester) async {
      await showInApplication(tester, input());
      for (final (key, character) in <(LogicalKeyboardKey, String)>[
        (.space, ' '),
        (.keyA, 'a'),
        (.comma, ','),
        (.enter, '\r'),
      ]) {
        expect(await tester.sendKeyEvent(key, character: character), isFalse);
      }
      expect(seen, isEmpty);
      expect(editor.model.getValue(), 'one two\nthree');
    });

    testWidgets('Alt with a letter goes to the application', (tester) async {
      await showInApplication(tester, input());
      await tester.sendKeyDownEvent(.altLeft);
      await tester.sendKeyEvent(.keyF, character: 'f');
      await tester.sendKeyUpEvent(.altLeft);
      expect(seen, contains(LogicalKeyboardKey.keyF));
    });

    testWidgets('Tab leaves a read-only editor', (tester) async {
      editor.configuration.updateOptions(EditorOptions(readOnly: true));
      await showInApplication(tester, input());
      expect(await tester.sendKeyEvent(.tab), isFalse);
      expect(seen, <LogicalKeyboardKey>[.tab]);
    });
  });

  testWidgets('the application can take a key first', (tester) async {
    final seen = <LogicalKeyboardKey>[];
    final released = <LogicalKeyboardKey>[];
    await show(
      tester,
      input(
        onKeyEvent: (_, event) {
          if (event is KeyUpEvent) {
            released.add(event.logicalKey);
            return .ignored;
          }
          seen.add(event.logicalKey);
          return switch (event.logicalKey) {
            .arrowRight => .handled,
            .arrowDown => .skipRemainingHandlers,
            _ => .ignored,
          };
        },
      ),
    );
    expect(await tester.sendKeyEvent(.arrowRight), isTrue);
    expect(await tester.sendKeyEvent(.arrowDown), isFalse);
    expect(editor.viewModel.selections, const [Selection(1, 1, 1, 1)]);
    expect(await tester.sendKeyEvent(.end), isTrue);
    expect(editor.viewModel.selections, const [Selection(1, 8, 1, 8)]);
    expect(seen, <LogicalKeyboardKey>[.arrowRight, .arrowDown, .end]);
    expect(released, seen);
  });

  testWidgets('gives a command its arguments', (tester) async {
    await show(
      tester,
      input(
        keyBindings: const [
          KeyBinding(
            CoreNavigationCommands.cursorMove,
            [.new(.f1)],
            weight: 0,
            arguments: {'to': 'right', 'value': 3},
          ),
        ],
      ),
    );
    expect(await tester.sendKeyEvent(.f1), isTrue);
    expect(editor.viewModel.selections, const [Selection(1, 4, 1, 4)]);
  });

  group('a command of two keys', () {
    const first = KeyPress(.keyK, ctrlCmd: true);
    late List<KeyPress?> pending;
    late List<String> ran;

    KeyBinding binding(
      String name,
      List<KeyPress> keys, {
      int weight = 0,
      bool whileInWidget = false,
    }) => KeyBinding(
      _Command(() => ran.add(name)),
      keys,
      weight: weight,
      whileInWidget: whileInWidget,
    );

    Widget inputWithLines({
      List<KeyBinding> more = const [],
      FocusOnKeyEventCallback? onKeyEvent,
      FocusNode? focusNode,
      IEditorClipboard? clipboard,
      Widget child = const SizedBox(),
    }) => input(
      keyBindings: [
        ...kTestKeyBindings,
        ...LinesCommands.keyBindings,
        binding('escape', const [.new(.escape)]),
        ...more,
      ],
      onPendingKeys: pending.add,
      onKeyEvent: onKeyEvent,
      focusNode: focusNode,
      clipboard: clipboard,
      child: child,
    );

    setUp(() {
      pending = [];
      ran = [];
      editor.model.setValue('one  \ntwo ');
    });

    testWidgets('waits for the second one', (tester) async {
      await show(tester, inputWithLines());
      expect(await pressKey(tester, 'KeyK', ['ctrlCmd']), isTrue);
      expect(pending, [first]);
      expect(editor.model.getValue(), 'one  \ntwo ');
      expect(await pressKey(tester, 'KeyX', ['ctrlCmd']), isTrue);
      expect(pending, [first, null]);
      expect(editor.model.getValue(), 'one\ntwo');
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('does nothing with another one, which is not typed', (
      tester,
    ) async {
      await show(tester, inputWithLines());
      for (final (key, character) in <(LogicalKeyboardKey, String?)>[
        (.keyA, 'a'),
        (.numpadAdd, '+'),
        (.f5, null),
        (.arrowDown, null),
        // It has a command of its own.
        (.escape, null),
      ]) {
        pending.clear();
        await pressKey(tester, 'KeyK', ['ctrlCmd']);
        const place = PhysicalKeyboardKey.keyA;
        Future<bool> down() => tester.sendKeyDownEvent(
          key,
          character: character,
          physicalKey: place,
        );
        expect(await down(), isTrue);
        expect(pending, [first, null]);
        // Not while it is held down either.
        expect(
          await tester.sendKeyRepeatEvent(
            key,
            character: character,
            physicalKey: place,
          ),
          isTrue,
        );
        await tester.sendKeyUpEvent(key, physicalKey: place);
        expect(editor.viewModel.selections, const [Selection(1, 1, 1, 1)]);
      }
      expect(ran, isEmpty);
      // Then it is as ever.
      expect(await tester.sendKeyEvent(.keyA, character: 'a'), isFalse);
      expect(await pressKey(tester, 'Escape'), isTrue);
      expect(ran, ['escape']);
      expect(editor.model.getValue(), 'one  \ntwo ');
    });

    testWidgets('is there once while its keys are held down', (tester) async {
      final clipboard = TestClipboard();
      await show(tester, inputWithLines(clipboard: clipboard));
      await tester.sendKeyDownEvent(.controlLeft);
      await tester.sendKeyDownEvent(.keyK);
      expect(await tester.sendKeyRepeatEvent(.keyK), isTrue);
      await tester.sendKeyUpEvent(.keyK);
      expect(pending, [first]);
      await tester.sendKeyDownEvent(.keyX);
      expect(editor.model.getValue(), 'one\ntwo');
      // Ctrl+X alone would cut.
      expect(await tester.sendKeyRepeatEvent(.keyX), isTrue);
      await tester.sendKeyUpEvent(.keyX);
      expect(editor.model.getValue(), 'one\ntwo');
      await tester.sendKeyDownEvent(.keyX);
      await tester.sendKeyUpEvent(.keyX);
      await tester.sendKeyUpEvent(.controlLeft);
      await tester.idle();
      expect(editor.model.getValue(), 'two');
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('waits while only modifiers are pressed', (tester) async {
      await show(tester, inputWithLines());
      await pressKey(tester, 'KeyK', ['ctrlCmd']);
      for (final key in <LogicalKeyboardKey>[
        .shiftLeft,
        .altLeft,
        .controlRight,
        .metaRight,
      ]) {
        expect(await tester.sendKeyEvent(key), isFalse);
      }
      expect(pending, [first]);
      expect(await pressKey(tester, 'KeyX', ['ctrlCmd']), isTrue);
      expect(editor.model.getValue(), 'one\ntwo');
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('waits for five seconds', (tester) async {
      await show(tester, inputWithLines());
      await pressKey(tester, 'KeyK', ['ctrlCmd']);
      await tester.pump(const Duration(milliseconds: 4999));
      expect(pending, [first]);
      await tester.pump(const Duration(milliseconds: 1));
      expect(pending, [first, null]);
      expect(await tester.sendKeyEvent(.keyA, character: 'a'), isFalse);
      expect(editor.model.getValue(), 'one  \ntwo ');
    });

    testWidgets('waits no more without the focus', (tester) async {
      final node = FocusNode();
      addTearDown(node.dispose);
      await show(tester, inputWithLines(focusNode: node));
      await pressKey(tester, 'KeyK', ['ctrlCmd']);
      node.unfocus();
      await tester.pump();
      expect(pending, [first, null]);
      node.requestFocus();
      await tester.pump();
      expect(await tester.sendKeyEvent(.keyA, character: 'a'), isFalse);
    });

    testWidgets('waits no more when the editor goes or is another one', (
      tester,
    ) async {
      await show(tester, inputWithLines());
      await pressKey(tester, 'KeyK', ['ctrlCmd']);
      await show(tester, inputWithLines());
      await tester.idle();
      expect(pending, [first, null]);
      await pressKey(tester, 'KeyK', ['ctrlCmd']);
      // Who listens is gone too then, as a rule.
      await show(tester, const SizedBox());
      await tester.idle();
      expect(pending, [first, null, first]);
    });

    testWidgets('can change the widget that hears of it', (tester) async {
      KeyPress? keys;
      await show(
        tester,
        StatefulBuilder(
          builder: (_, setState) => input(
            key: ValueKey(keys == null),
            keyBindings: LinesCommands.keyBindings,
            onPendingKeys: (value) => setState(() => keys = value),
          ),
        ),
      );
      await pressKey(tester, 'KeyK', ['ctrlCmd']);
      expect(keys, first);
      // It is another widget now, which waits for nothing.
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(await tester.sendKeyEvent(.keyA, character: 'a'), isFalse);
    });

    testWidgets('runs also when who hears of its keys fails', (tester) async {
      final errors = <Object>[];
      final previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
      await show(
        tester,
        input(
          keyBindings: LinesCommands.keyBindings,
          onPendingKeys: (keys) => throw StateError('$keys'),
        ),
      );
      expect(await pressKey(tester, 'KeyK', ['ctrlCmd']), isTrue);
      expect(await pressKey(tester, 'KeyX', ['ctrlCmd']), isTrue);
      expect(errors, hasLength(2));
      expect(editor.model.getValue(), 'one\ntwo');
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('gets its second key before an input method', (tester) async {
      operatingSystem = .macintosh;
      addTearDown(() => operatingSystem = .linux);
      final system = TestSystem(tester);
      await show(tester, inputWithLines());
      await tester.idle();
      await system.compose('ti');
      expect(await pressKey(tester, 'KeyK', ['ctrlCmd']), isTrue);
      expect(await tester.sendKeyDownEvent(.keyA, character: 'a'), isTrue);
      expect(pending, [first, null]);
      expect(await tester.sendKeyRepeatEvent(.keyA, character: 'a'), isTrue);
      await tester.sendKeyUpEvent(.keyA);
      // The next ones are for the input method again, also when they are held.
      expect(await tester.sendKeyDownEvent(.keyA, character: 'a'), isFalse);
      expect(await tester.sendKeyRepeatEvent(.keyA, character: 'a'), isFalse);
      await tester.sendKeyUpEvent(.keyA);
      expect(editor.model.getValue(), 'tione  \ntwo ');
      expect(await pressKey(tester, 'KeyK', ['ctrlCmd']), isTrue);
      expect(await pressKey(tester, 'KeyX', ['ctrlCmd']), isTrue);
      expect(editor.model.getValue(), 'tione\ntwo');
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('lets the application hear its keys that are held', (
      tester,
    ) async {
      final heard = <Type>[];
      await show(
        tester,
        inputWithLines(
          onKeyEvent: (_, event) {
            if (event.logicalKey == .keyK) heard.add(event.runtimeType);
            return .ignored;
          },
        ),
      );
      await tester.sendKeyDownEvent(.controlLeft);
      await tester.sendKeyDownEvent(.keyK);
      expect(await tester.sendKeyRepeatEvent(.keyK), isTrue);
      await tester.sendKeyUpEvent(.keyK);
      await tester.sendKeyUpEvent(.controlLeft);
      expect(heard, [KeyDownEvent, KeyRepeatEvent, KeyUpEvent]);
      expect(pending, [first]);
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('gets its second key before a field that composes', (
      tester,
    ) async {
      operatingSystem = .macintosh;
      addTearDown(() => operatingSystem = .linux);
      final field = TextEditingController();
      final inner = FocusNode();
      addTearDown(field.dispose);
      addTearDown(inner.dispose);
      await show(
        tester,
        MediaQuery(
          data: const MediaQueryData(),
          child: inputWithLines(
            more: [
              binding('field', const [
                KeyPress(.keyM, ctrlCmd: true, then: first),
              ], whileInWidget: true),
            ],
            child: EditableText(
              controller: field,
              focusNode: inner,
              style: const TextStyle(),
              cursorColor: const Color(0xff000000),
              backgroundCursorColor: const Color(0xff000000),
            ),
          ),
        ),
      );
      inner.requestFocus();
      await tester.pump();
      field.value = const TextEditingValue(
        text: 'ti',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      );
      expect(await tester.sendKeyEvent(.keyA, character: 'a'), isFalse);
      expect(await pressKey(tester, 'KeyM', ['ctrlCmd']), isTrue);
      expect(await tester.sendKeyDownEvent(.keyA, character: 'a'), isTrue);
      expect(await tester.sendKeyRepeatEvent(.keyA, character: 'a'), isTrue);
      await tester.sendKeyUpEvent(.keyA);
      expect(pending, const [KeyPress(.keyM, ctrlCmd: true), null]);
      expect(await tester.sendKeyEvent(.keyA, character: 'a'), isFalse);
      expect(ran, isEmpty);
    });

    testWidgets('waits no more after a key for the application', (
      tester,
    ) async {
      await show(
        tester,
        inputWithLines(
          onKeyEvent: (_, event) =>
              event.logicalKey == .f5 || event.logicalKey == .shiftLeft
              ? .handled
              : .ignored,
        ),
      );
      await pressKey(tester, 'KeyK', ['ctrlCmd']);
      // A modifier alone does not count here either.
      expect(await tester.sendKeyEvent(.shiftLeft), isTrue);
      expect(pending, [first]);
      expect(await tester.sendKeyEvent(.f5), isTrue);
      expect(pending, [first, null]);
    });

    testWidgets('does not wait when it cannot run', (tester) async {
      editor.configuration.updateOptions(EditorOptions(readOnly: true));
      await show(tester, inputWithLines());
      expect(await pressKey(tester, 'KeyK', ['ctrlCmd']), isFalse);
      expect(pending, isEmpty);
    });

    testWidgets('leaves its first key to one with a greater weight', (
      tester,
    ) async {
      await show(
        tester,
        inputWithLines(
          more: [
            binding('strong', const [first], weight: 1000),
          ],
        ),
      );
      expect(await pressKey(tester, 'KeyK', ['ctrlCmd']), isTrue);
      expect(ran, ['strong']);
      expect(pending, isEmpty);
    });

    testWidgets('can be one of a widget inside', (tester) async {
      final inner = FocusNode();
      addTearDown(inner.dispose);
      await show(
        tester,
        inputWithLines(
          more: [
            binding('widget', const [
              .new(.keyM, ctrlCmd: true, then: .new(.keyM)),
            ], whileInWidget: true),
          ],
          child: Focus(focusNode: inner, child: const SizedBox()),
        ),
      );
      inner.requestFocus();
      await tester.pump();
      expect(await pressKey(tester, 'KeyK', ['ctrlCmd']), isFalse);
      expect(await pressKey(tester, 'KeyM', ['ctrlCmd']), isTrue);
      expect(await pressKey(tester, 'KeyM'), isTrue);
      expect(ran, ['widget']);
      expect(await pressKey(tester, 'KeyM', ['ctrlCmd']), isTrue);
      expect(await pressKey(tester, 'KeyA'), isTrue);
      expect(await pressKey(tester, 'KeyM'), isFalse);
      expect(ran, ['widget']);
    });
  });

  testWidgets('a digit counts before the sign on its key', (tester) async {
    final ran = <String>[];
    KeyBinding binding(String name, KeyPress key) =>
        KeyBinding(_Command(() => ran.add(name)), [key], weight: 0);
    final slash = binding('slash', const .new(.slash, ctrlCmd: true));
    final digit = binding(
      'digit',
      const .new(.digit7, ctrlCmd: true, shift: true),
    );
    // As on a German keyboard.
    Future<bool> press() async {
      await tester.sendKeyDownEvent(.controlLeft);
      await tester.sendKeyDownEvent(.shiftLeft);
      final isHandled = await tester.sendKeyEvent(.digit7, character: '/');
      await tester.sendKeyUpEvent(.shiftLeft);
      await tester.sendKeyUpEvent(.controlLeft);
      return isHandled;
    }

    await show(tester, input(keyBindings: [slash]));
    expect(await press(), isTrue);
    await show(tester, input(keyBindings: [slash, digit]));
    expect(await press(), isTrue);
    await show(tester, input());
    expect(await press(), isFalse);
    expect(ran, ['slash', 'digit']);
  });

  testWidgets('a screen reader on Windows keeps its keys', (tester) async {
    addTearDown(() => operatingSystem = .linux);
    operatingSystem = .windows;
    await show(tester, input());
    expect(await pressKey(tester, 'ArrowRight', ['ctrlCmd']), isTrue);
    editor.configuration.updateOptions(
      EditorOptions(accessibilitySupport: .enabled),
    );
    expect(await pressKey(tester, 'ArrowRight', ['ctrlCmd']), isFalse);
    // The model of the view waits a moment before it wraps anew.
    await tester.pump(const Duration(seconds: 1));
  });

  group('an error of a command', () {
    late List<Object> errors;

    setUp(() {
      errors = [];
      final previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
    });

    for (final (name, run) in <(String, FutureOr<void> Function())>[
      ('at once', () => throw StateError('test')),
      ('later', () async => throw StateError('test')),
    ]) {
      testWidgets('$name is reported, and the key is not typed', (
        tester,
      ) async {
        await show(
          tester,
          input(
            keyBindings: [
              KeyBinding(_Command(run), const [.new(.keyA)], weight: 0),
            ],
          ),
        );
        expect(await tester.sendKeyEvent(.keyA), isTrue);
        await tester.pump();
        expect(errors, [isStateError]);
      });
    }
  });

  // Upstream: src/vs/editor/test/browser/controller/nativeEditContextUtils.test.ts,
  // with a scope of its own in the place of another document.
  group('NativeEditContextUtils', () {
    testWidgets('tracks focus in the DOM node owner document', (tester) async {
      final node = FocusNode();
      addTearDown(node.dispose);
      await show(
        tester,
        FocusScope(child: input(focusNode: node, autofocus: false)),
      );
      node.requestFocus();
      await tester.pump();
      expect(tester.binding.focusManager.primaryFocus, node);
      expect(focus, [true]);
    });
  });

  group('a widget inside of the editor', () {
    late List<String> told;
    late List<String> ran;
    late FocusNode node;
    late FocusNode inner;
    late TextEditingController field;

    setUp(() {
      told = [];
      ran = [];
      node = FocusNode();
      inner = FocusNode();
      field = TextEditingController(text: 'abc');
      addTearDown(node.dispose);
      addTearDown(inner.dispose);
      addTearDown(field.dispose);
      final listener = editor.viewModel.onEvent.listen((event) {
        switch (event) {
          case FocusChangedEvent(:final hasFocus):
            told.add('text $hasFocus');
          case WidgetFocusChangedEvent(:final hasFocus):
            told.add('widget $hasFocus');
          default:
        }
      });
      addTearDown(listener.dispose);
      final previous = operatingSystem;
      addTearDown(() => operatingSystem = previous);
    });

    /// An editor with a field for text in it, inside of an application.
    Widget withField({TestEditor? of, bool isInPortal = false}) {
      final text = EditableText(
        controller: field,
        focusNode: inner,
        style: const TextStyle(),
        cursorColor: const Color(0xff000000),
        backgroundCursorColor: const Color(0xff000000),
      );
      return MediaQuery(
        data: const MediaQueryData(),
        child: DefaultTextEditingShortcuts(
          child: Overlay.wrap(
            child: input(
              of: of,
              focusNode: node,
              keyBindings: [
                ...kTestKeyBindings,
                KeyBinding(
                  _Command(() => ran.add('close')),
                  const [KeyPress(.escape), KeyPress(.keyW, ctrlCmd: true)],
                  weight: KeyBindingWeight.editorContrib,
                  whileInWidget: true,
                ),
              ],
              child: isInPortal
                  ? OverlayPortal.overlayChildLayoutBuilder(
                      controller: OverlayPortalController()..show(),
                      overlayChildBuilder: (_, _) => text,
                      child: const SizedBox(),
                    )
                  : text,
            ),
          ),
        ),
      );
    }

    for (final isInPortal in [false, true]) {
      final place = isInPortal ? 'in an overlay' : 'beside the text';
      testWidgets('has its own keys $place', (tester) async {
        await show(tester, withField(isInPortal: isInPortal));
        inner.requestFocus();
        await tester.pump();
        field.selection = const TextSelection.collapsed(offset: 3);
        await pressKey(tester, 'ArrowLeft');
        await pressKey(tester, 'Backspace');
        expect(field.text, 'ac');
        await pressKey(tester, 'KeyA', ['ctrlCmd']);
        expect(
          field.selection,
          const TextSelection(baseOffset: 0, extentOffset: 2),
        );
        await pressKey(tester, 'Tab');
        await pressKey(tester, 'Enter');
        expect(editor.model.getValue(), 'one two\nthree');
        expect(editor.viewModel.selections, const [Selection(1, 1, 1, 1)]);
        expect(ran, isEmpty);
      });
    }

    testWidgets('leaves the commands that hold for it too', (tester) async {
      await show(tester, withField());
      inner.requestFocus();
      await tester.pump();
      expect(await pressKey(tester, 'Escape'), isTrue);
      expect(ran, ['close']);
      node.requestFocus();
      await tester.pump();
      expect(await pressKey(tester, 'Escape'), isTrue);
      expect(ran, ['close', 'close']);
    });

    testWidgets('keeps a key for what it composes', (tester) async {
      await show(tester, withField());
      inner.requestFocus();
      await tester.pump();
      for (final (OperatingSystem os, isEscape, isShortcut) in [
        // The input method has had both.
        (.windows, true, true),
        // Cmd is for the application first.
        (.macintosh, false, true),
        (.linux, false, false),
      ]) {
        operatingSystem = os;
        field.value = const TextEditingValue(
          text: 'ti',
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange(start: 0, end: 2),
        );
        ran.clear();
        await pressKey(tester, 'Escape');
        expect(ran, [if (isEscape) 'close'], reason: os.name);
        ran.clear();
        await pressKey(tester, 'KeyW', ['ctrlCmd']);
        expect(ran, [if (isShortcut) 'close'], reason: os.name);
        field.value = const TextEditingValue(text: 'ti');
        ran.clear();
        await pressKey(tester, 'Escape');
        expect(ran, ['close'], reason: os.name);
      }
    });

    testWidgets('keeps the focus in the editor', (tester) async {
      await show(tester, withField());
      expect(told, ['widget true', 'text true']);
      told.clear();
      inner.requestFocus();
      await tester.pump();
      expect(told, ['text false']);
      node.requestFocus();
      await tester.pump();
      expect(told, ['text false', 'text true']);
      told.clear();
      node.unfocus();
      await tester.pump();
      expect(told, ['text false', 'widget false']);
      told.clear();
      inner.requestFocus();
      await tester.pump();
      expect(told, ['widget true']);
      inner.unfocus();
      await tester.pump();
      expect(told, ['widget true', 'widget false']);
    });

    testWidgets('tells of its focus to the text that is shown', (tester) async {
      final other = TestEditor('other');
      addTearDown(other.dispose);
      final events = <Object>[];
      final listener = other.viewModel.onEvent.listen(events.add);
      addTearDown(listener.dispose);
      await show(tester, withField());
      inner.requestFocus();
      await tester.pump();
      told.clear();
      await show(tester, withField(of: other));
      expect(told, ['widget false']);
      expect(events.whereType<FocusChangedEvent>(), isEmpty);
      expect(
        events.whereType<WidgetFocusChangedEvent>().single.hasFocus,
        isTrue,
      );
      events.clear();
      await show(tester, const SizedBox());
      expect(
        events.whereType<WidgetFocusChangedEvent>().single.hasFocus,
        isFalse,
      );
    });

    testWidgets('keeps it when another widget shows the editor', (
      tester,
    ) async {
      await show(tester, withField());
      inner.requestFocus();
      await tester.pump();
      told.clear();
      await show(tester, Center(child: withField()));
      await tester.pump();
      expect(inner.hasPrimaryFocus, isTrue);
      expect(told, isEmpty);
      expect(await pressKey(tester, 'Escape'), isTrue);
    });

    group('that goes with the focus', () {
      Widget plain({Widget? child, FocusNode? of, TestEditor? editor}) => input(
        of: editor,
        focusNode: of ?? node,
        autofocus: false,
        child: child ?? const SizedBox(),
      );
      Widget inside([FocusNode? own]) =>
          Focus(focusNode: own ?? inner, child: const SizedBox());

      testWidgets('leaves an editor without it', (tester) async {
        await show(tester, plain(child: inside()));
        inner.requestFocus();
        await tester.pump();
        expect(told, ['widget true']);
        await show(tester, plain());
        expect(node.hasFocus, isFalse);
        expect(told, ['widget true', 'widget false']);
        final other = TestEditor('other');
        addTearDown(other.dispose);
        final events = <Object>[];
        final listener = other.viewModel.onEvent.listen(events.add);
        addTearDown(listener.dispose);
        await show(tester, plain(editor: other));
        expect(events, isEmpty);
      });

      testWidgets('by a part that the editor does not build', (tester) async {
        final isOpen = ValueNotifier(true);
        addTearDown(isOpen.dispose);
        await show(
          tester,
          plain(
            child: ValueListenableBuilder(
              valueListenable: isOpen,
              builder: (_, value, _) => value ? inside() : const SizedBox(),
            ),
          ),
        );
        inner.requestFocus();
        await tester.pump();
        isOpen.value = false;
        await tester.pump();
        expect(told, ['widget true', 'widget false']);
      });

      testWidgets('or gets another node', (tester) async {
        await show(tester, plain(child: inside()));
        inner.requestFocus();
        await tester.pump();
        final second = FocusNode();
        addTearDown(second.dispose);
        await show(tester, plain(child: inside(second)));
        expect(node.hasFocus, isFalse);
        expect(told, ['widget true', 'widget false']);
      });

      testWidgets('gives it back to the text', (tester) async {
        final system = TestSystem(tester);
        await show(tester, plain(child: inside()));
        node.requestFocus();
        await tester.pump();
        inner.requestFocus();
        await tester.pump();
        expect(system.isConnected, isFalse);
        told.clear();
        await show(tester, plain());
        expect(told, ['text true']);
        expect(system.isConnected, isTrue);
      });

      testWidgets('moves out of the editor and in again', (tester) async {
        final key = GlobalKey();
        final moving = Focus(
          key: key,
          focusNode: inner,
          child: const SizedBox(),
        );
        Widget row({required bool isInside}) => Column(
          children: [
            Expanded(child: plain(child: isInside ? moving : null)),
            if (!isInside) moving,
          ],
        );
        await show(tester, row(isInside: true));
        inner.requestFocus();
        await tester.pump();
        await show(tester, row(isInside: false));
        expect(inner.hasPrimaryFocus, isTrue);
        expect(told, ['widget true', 'widget false']);
        await show(tester, row(isInside: true));
        expect(inner.hasPrimaryFocus, isTrue);
        expect(told, ['widget true', 'widget false', 'widget true']);
      });

      testWidgets('is still there when only the node of the editor goes', (
        tester,
      ) async {
        await show(tester, plain(child: inside()));
        inner.requestFocus();
        await tester.pump();
        final second = FocusNode();
        addTearDown(second.dispose);
        await show(tester, plain(of: second, child: inside()));
        expect(second.hasFocus, isTrue);
        expect(told, ['widget true']);
        inner.unfocus();
        await tester.pump();
        expect(told, ['widget true', 'widget false']);
      });
    });

    testWidgets('keeps its keys from the application of the text', (
      tester,
    ) async {
      final heard = <LogicalKeyboardKey>[];
      await show(
        tester,
        input(
          onKeyEvent: (_, event) {
            heard.add(event.logicalKey);
            return .ignored;
          },
          child: Focus(focusNode: inner, child: const SizedBox()),
        ),
      );
      inner.requestFocus();
      await tester.pump();
      await pressKey(tester, 'Escape');
      expect(heard, isEmpty);
    });

    testWidgets('repeats a command while its key is held', (tester) async {
      await show(tester, withField());
      inner.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(.escape);
      expect(await tester.sendKeyRepeatEvent(.escape), isTrue);
      await tester.sendKeyUpEvent(.escape);
      expect(ran, ['close', 'close']);
    });

    testWidgets('composes nothing when it is no field', (tester) async {
      await show(
        tester,
        input(
          keyBindings: [
            KeyBinding(
              _Command(() => ran.add('close')),
              const [KeyPress(.escape)],
              weight: KeyBindingWeight.editorContrib,
              whileInWidget: true,
            ),
          ],
          child: Focus(focusNode: inner, child: const SizedBox()),
        ),
      );
      inner.requestFocus();
      await tester.pump();
      for (final it in OperatingSystem.values) {
        operatingSystem = it;
        ran.clear();
        expect(await pressKey(tester, 'Escape'), isTrue, reason: it.name);
        expect(ran, ['close'], reason: it.name);
      }
    });

    testWidgets('composes nothing when that is empty', (tester) async {
      await show(tester, withField());
      inner.requestFocus();
      await tester.pump();
      field.value = const TextEditingValue(
        text: 'ti',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange.collapsed(2),
      );
      await pressKey(tester, 'Escape');
      expect(ran, ['close']);
    });

    testWidgets('may hear of the focus and dispose of the editor', (
      tester,
    ) async {
      for (final isAtWidget in [true, false]) {
        final own = TestEditor('own');
        final listener = own.viewModel.onEvent.listen((event) {
          if (isAtWidget
              ? event is WidgetFocusChangedEvent
              : event is FocusChangedEvent) {
            own.dispose();
          }
        });
        addTearDown(listener.dispose);
        await show(tester, input(of: own));
        expect(tester.takeException(), isNull);
        await show(tester, const SizedBox());
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('gives the focus to an editor that comes later', (
      tester,
    ) async {
      await show(tester, Focus(focusNode: node, child: const SizedBox()));
      node.requestFocus();
      await tester.pump();
      await show(tester, Center(child: withField()));
      expect(told, ['widget true', 'text true']);
    });
  });

  group('focus', () {
    testWidgets('is told to the view model', (tester) async {
      final node = FocusNode();
      addTearDown(node.dispose);
      await show(tester, input(focusNode: node, autofocus: false));
      expect(focus, isEmpty);
      expect(await tester.sendKeyEvent(.arrowRight), isFalse);
      expect(editor.viewModel.selections, const [Selection(1, 1, 1, 1)]);

      node.requestFocus();
      await tester.pump();
      expect(focus, [true]);
      expect(await tester.sendKeyEvent(.arrowRight), isTrue);

      node.unfocus();
      await tester.pump();
      expect(focus, [true, false]);
    });

    testWidgets('is lost to a widget inside of the editor', (tester) async {
      final inner = FocusNode();
      addTearDown(inner.dispose);
      await show(
        tester,
        input(
          child: Focus(focusNode: inner, child: const SizedBox()),
        ),
      );
      expect(focus, [true]);
      inner.requestFocus();
      await tester.pump();
      expect(focus, [true, false]);
      expect(await tester.sendKeyEvent(.arrowRight), isFalse);
      expect(editor.viewModel.selections, const [Selection(1, 1, 1, 1)]);
    });

    testWidgets('is lost with the window and comes back', (tester) async {
      testSystem = .macOS;
      final manager = tester.binding.focusManager
        ..listenToApplicationLifecycleChangesIfSupported();
      await show(tester, input());
      tester.binding.handleAppLifecycleStateChanged(.inactive);
      await tester.pump();
      expect(focus, [true, false]);
      tester.binding.handleAppLifecycleStateChanged(.resumed);
      await tester.pump();
      expect(focus, [true, false, true]);
      expect(manager.primaryFocus, isNotNull);
      testSystem = null;
    });

    testWidgets('ends with the widget, and its node too', (tester) async {
      await show(tester, input());
      final node = tester.binding.focusManager.primaryFocus!;
      await tester.pumpWidget(const SizedBox());
      expect(focus, [true, false]);
      expect(() => node.addListener(() {}), throwsFlutterError);
    });

    testWidgets('stays when another widget shows the editor', (tester) async {
      await show(tester, input());
      await show(tester, Center(child: input()));
      await tester.pump();
      expect(focus.last, isTrue);
      expect(await tester.sendKeyEvent(.arrowRight), isTrue);
    });

    testWidgets('is told when the node has it already', (tester) async {
      final system = TestSystem(tester);
      final node = FocusNode();
      addTearDown(node.dispose);
      await show(tester, input(focusNode: node));
      await show(tester, Center(child: input(focusNode: node)));
      expect(node.hasPrimaryFocus, isTrue);
      expect(focus.last, isTrue);
      final other = TestEditor('other');
      addTearDown(other.dispose);
      final events = <bool>[];
      final listener = other.viewModel.onEvent.listen((event) {
        if (event case FocusChangedEvent(:final hasFocus)) {
          events.add(hasFocus);
        }
      });
      addTearDown(listener.dispose);
      await show(tester, input(focusNode: node, of: other));
      expect(focus.last, isFalse);
      expect(events, [true]);
      expect(system.isConnected, isTrue);
      expect(system.value.text, 'other');
    });

    group('goes from one editor to another:', () {
      late TestEditor other;
      late List<String> told;
      late Map<TestEditor, FocusNode> texts;
      late Map<TestEditor, FocusNode> widgets;

      void hear(TestEditor of, String name) {
        final listener = of.viewModel.onEvent.listen((event) {
          switch (event) {
            case FocusChangedEvent(:final hasFocus):
              told.add('$name: text $hasFocus');
            case WidgetFocusChangedEvent(:final hasFocus):
              told.add('$name: widget $hasFocus');
            default:
          }
        });
        addTearDown(listener.dispose);
      }

      setUp(() {
        other = TestEditor('other');
        addTearDown(other.dispose);
        told = [];
        texts = {editor: FocusNode(), other: FocusNode()};
        widgets = {editor: FocusNode(), other: FocusNode()};
        for (final node in [...texts.values, ...widgets.values]) {
          addTearDown(node.dispose);
        }
        hear(editor, 'one');
        hear(other, 'other');
      });

      Widget one(TestEditor of, {Widget? child}) => input(
        key: ObjectKey(of),
        of: of,
        focusNode: texts[of],
        autofocus: false,
        child: child ?? Focus(focusNode: widgets[of], child: const SizedBox()),
      );

      Widget both({required bool isOtherFirst}) => Column(
        children: [
          for (final it in isOtherFirst ? [other, editor] : [editor, other])
            Expanded(child: one(it)),
        ],
      );

      for (final isOtherFirst in [false, true]) {
        final order = isOtherFirst ? 'made last' : 'made first';
        testWidgets('that which loses it hears first, $order', (tester) async {
          final system = TestSystem(tester);
          await show(tester, both(isOtherFirst: isOtherFirst));
          texts[editor]!.requestFocus();
          await tester.pump();
          for (final (from, to, isTo) in [
            ('one', 'other', other),
            ('other', 'one', editor),
          ]) {
            told.clear();
            texts[isTo]!.requestFocus();
            await tester.pump();
            expect(told, [
              '$from: text false',
              '$from: widget false',
              '$to: widget true',
              '$to: text true',
            ]);
            expect(system.isConnected, isTrue);
            expect(system.value.text, isTo.model.getLineContent(1));
          }
          widgets[editor]!.requestFocus();
          await tester.pump();
          for (final (from, to, isTo) in [
            ('one', 'other', other),
            ('other', 'one', editor),
          ]) {
            told.clear();
            widgets[isTo]!.requestFocus();
            await tester.pump();
            expect(told, ['$from: widget false', '$to: widget true']);
          }
          expect(system.isConnected, isFalse);
        });

        testWidgets('that which goes hears first, $order', (tester) async {
          await show(tester, both(isOtherFirst: isOtherFirst));
          for (final (gone, stays, name, nextName) in [
            (editor, other, 'one', 'other'),
            (other, editor, 'other', 'one'),
          ]) {
            texts[gone]!.requestFocus();
            await tester.pump();
            told.clear();
            texts[stays]!.requestFocus();
            await show(tester, Column(children: [Expanded(child: one(stays))]));
            expect(told, [
              '$name: text false',
              '$name: widget false',
              '$nextName: widget true',
              '$nextName: text true',
            ]);
            await show(tester, both(isOtherFirst: isOtherFirst));
          }
        });
      }

      testWidgets('and back when only the text of the other is gone', (
        tester,
      ) async {
        final system = TestSystem(tester);
        // It is not disposed of at the end, as its view model cannot be any more.
        final broken = _EditorWithLostText('broken');
        for (final nodes in [texts, widgets]) {
          addTearDown((nodes[broken] = FocusNode()).dispose);
        }
        await show(
          tester,
          Column(
            children: [
              for (final it in [broken, editor]) Expanded(child: one(it)),
            ],
          ),
        );
        texts[editor]!.requestFocus();
        await tester.pump();
        final listener = editor.viewModel.onEvent.listen((event) {
          if (event case FocusChangedEvent(hasFocus: false)) {
            broken.lost.dispose();
          }
        });
        addTearDown(listener.dispose);
        texts[broken]!.requestFocus();
        await tester.pump();
        expect(tester.takeException(), isNotNull);
        texts[editor]!.requestFocus();
        await tester.pump();
        await system.type('x');
        expect(editor.model.getLineContent(1), 'xone two');
        // The tokens of the line come a little later, and after them what can be folded.
        await tester.pump(const Duration(milliseconds: 250));
      });

      testWidgets('and nothing listens when all have gone', (tester) async {
        final manager = tester.binding.focusManager;
        // ignore: invalid_use_of_protected_member
        bool isHeard() => manager.hasListeners;
        await show(tester, const SizedBox());
        expect(isHeard(), isFalse);
        await show(tester, both(isOtherFirst: false));
        expect(isHeard(), isTrue);
        await show(tester, one(other));
        expect(isHeard(), isTrue);
        await show(tester, const SizedBox());
        expect(isHeard(), isFalse);
      });

      testWidgets('of which one is inside of the other', (tester) async {
        await show(tester, one(editor, child: one(other)));
        texts[editor]!.requestFocus();
        await tester.pump();
        told.clear();
        texts[other]!.requestFocus();
        await tester.pump();
        expect(told, [
          'one: text false',
          'other: widget true',
          'other: text true',
        ]);
        told.clear();
        texts[editor]!.requestFocus();
        await tester.pump();
        expect(told, [
          'other: text false',
          'other: widget false',
          'one: text true',
        ]);
      });

      testWidgets('of two that show the same text, nobody hears', (
        tester,
      ) async {
        final second = FocusNode();
        addTearDown(second.dispose);
        await show(
          tester,
          Column(
            children: [
              Expanded(child: one(editor)),
              Expanded(child: input(focusNode: second, autofocus: false)),
            ],
          ),
        );
        texts[editor]!.requestFocus();
        await tester.pump();
        told.clear();
        second.requestFocus();
        await tester.pump();
        texts[editor]!.requestFocus();
        await tester.pump();
        expect(told, isEmpty);
      });
    });

    testWidgets('ends when the system closes the input, for each node', (
      tester,
    ) async {
      final system = TestSystem(tester);
      final nodes = [FocusNode(), FocusNode()];
      for (final node in nodes) {
        addTearDown(node.dispose);
      }
      await show(tester, input(focusNode: nodes.first));
      nodes.last.requestFocus();
      await show(tester, input(focusNode: nodes.last));
      await tester.pump();
      expect(nodes.last.hasPrimaryFocus, isTrue);
      expect(system.isConnected, isTrue);
      await system.call('TextInputClient.onConnectionClosed');
      await tester.pump();
      expect(nodes.last.hasPrimaryFocus, isFalse);
      expect(focus.last, isFalse);
      nodes.last.requestFocus();
      await tester.pump();
      expect(system.isConnected, isTrue);
    });

    group('of a node that the application uses elsewhere', () {
      late FocusNode node;
      late ValueNotifier<bool> isShown;
      setUp(() {
        node = FocusNode();
        isShown = ValueNotifier(false);
        addTearDown(node.dispose);
        addTearDown(isShown.dispose);
      });

      Widget either() => ValueListenableBuilder(
        valueListenable: isShown,
        builder: (_, value, _) => value
            ? input(focusNode: node, autofocus: false)
            : Focus(focusNode: node, child: const SizedBox()),
      );

      testWidgets('is nothing to an editor that has gone', (tester) async {
        final system = TestSystem(tester);
        isShown.value = true;
        await show(tester, either());
        isShown.value = false;
        await tester.pump();
        node.requestFocus();
        await tester.pump();
        expect(node.hasPrimaryFocus, isTrue);
        expect(focus, isEmpty);
        expect(system.isConnected, isFalse);
      });

      testWidgets('is nothing to one that goes at once', (tester) async {
        final system = TestSystem(tester);
        await show(tester, either());
        node.requestFocus();
        await tester.pump();
        for (final value in [true, false]) {
          isShown.value = value;
          tester.binding.drawFrame();
        }
        await tester.pump();
        expect(node.hasPrimaryFocus, isTrue);
        expect(focus, isEmpty);
        expect(system.isConnected, isFalse);
      });
    });

    testWidgets('is not taken without being asked for', (tester) async {
      await show(
        tester,
        EditorInput(
          editor: TestCommandEditor(editor),
          viewModel: editor.viewModel,
          commands: TestCommands(editor),
          view: null,
          keyBindings: kTestKeyBindings,
          child: const SizedBox(),
        ),
      );
      expect(focus, isEmpty);
    });

    testWidgets('of another editor is not told without it', (tester) async {
      await show(tester, input(autofocus: false));
      final other = TestEditor('other');
      addTearDown(other.dispose);
      final events = <Object>[];
      final listener = other.viewModel.onEvent.listen(events.add);
      addTearDown(listener.dispose);
      await show(tester, input(autofocus: false, of: other));
      expect(events.whereType<FocusChangedEvent>(), isEmpty);
      expect(focus, isEmpty);
    });

    testWidgets('ends with an editor that ends with its widget', (
      tester,
    ) async {
      final own = TestEditor('own');
      final events = <Object>[];
      final viewEvents = _ViewEvents();
      own.viewModel
        ..onEvent.listen(events.add)
        ..addViewEventHandler(viewEvents);
      await show(
        tester,
        TestOwner(
          onDispose: own.dispose,
          child: input(of: own),
        ),
      );
      expect(events.whereType<FocusChangedEvent>().single.hasFocus, isTrue);
      events.clear();
      viewEvents.events.clear();
      await show(tester, const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(events, isEmpty);
      expect(viewEvents.events, isEmpty);
    });

    testWidgets('has one connection to the system, which goes with it', (
      tester,
    ) async {
      final system = TestSystem(tester);
      final commands = TestCommands(editor);
      await show(tester, input(commands: commands));
      expect(system.value.text, 'one two');
      system.calls.clear();
      await show(tester, input(commands: commands));
      expect(system.calls, isEmpty);

      final other = TestEditor('other');
      addTearDown(other.dispose);
      await show(tester, input(of: other));
      expect(system.value.text, 'other');
      await system.type('x');
      expect(other.model.getValue(), 'xother');
      expect(editor.model.getValue(), isNot(contains('x')));

      await show(tester, const SizedBox());
      expect(system.isConnected, isFalse);
    });

    testWidgets('keeps its connection when it moves among the widgets', (
      tester,
    ) async {
      final system = TestSystem(tester);
      final node = FocusNode();
      addTearDown(node.dispose);
      await show(tester, input(focusNode: node));
      final moved = KeyedSubtree(
        key: GlobalKey(),
        child: input(focusNode: node),
      );
      await show(tester, moved);
      system.calls.clear();
      await show(tester, Center(child: moved));
      expect(system.calls, isNot(contains('TextInput.setClient')));
      expect(node.hasPrimaryFocus, isTrue);
      await system.type('x');
      expect(editor.model.getValue(), startsWith('xone two'));
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('has the commands of the present widget', (tester) async {
      final system = TestSystem(tester);
      final [first, second] = [_Commands(editor), _Commands(editor)];
      await show(tester, input(commands: first));
      await show(tester, input(commands: second));
      await system.type('x');
      expect(first.typed, isEmpty);
      expect(second.typed, ['x']);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('of another node opens and closes the connection', (
      tester,
    ) async {
      final system = TestSystem(tester);
      final [first, second] = [FocusNode(), FocusNode()];
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      final commands = TestCommands(editor);
      Widget page(FocusNode node, FocusNode button) => Column(
        children: [
          input(focusNode: node, commands: commands, autofocus: false),
          Focus(focusNode: button, child: const SizedBox()),
        ],
      );
      await show(tester, page(first, second));
      second.requestFocus();
      await tester.pump();
      expect(system.isConnected, isFalse);
      await show(tester, page(second, first));
      expect(system.isConnected, isTrue);
      await show(tester, page(first, second));
      expect(system.isConnected, isFalse);
    });

    testWidgets('goes between two widgets of one editor', (tester) async {
      final [first, second] = [FocusNode(), FocusNode()];
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      Widget page({bool hasFirst = true}) => Column(
        children: [
          if (hasFirst)
            input(focusNode: first, autofocus: false)
          else
            const SizedBox(),
          input(focusNode: second, autofocus: false),
        ],
      );
      await show(tester, page());
      first.requestFocus();
      await tester.pump();
      // The second one hears of it first when it goes to the first one again.
      for (final node in [second, first, second]) {
        node.requestFocus();
        await tester.pump();
        expect(focus.last, isTrue);
      }
      await show(tester, page(hasFirst: false));
      expect(focus.last, isTrue);
      second.unfocus();
      await tester.pump();
      expect(focus.last, isFalse);
    });

    testWidgets('can change a widget that listens', (tester) async {
      final other = TestEditor('other');
      addTearDown(other.dispose);
      var text = '';
      late StateSetter setText;
      for (final it in [editor, other]) {
        final listener = it.viewModel.onEvent.listen((event) {
          if (event case FocusChangedEvent(:final hasFocus)) {
            setText(() => text += '$hasFocus ');
          }
        });
        addTearDown(listener.dispose);
      }
      Widget page(Widget child) => Column(
        children: [
          StatefulBuilder(
            builder: (_, setState) {
              setText = setState;
              return Text(text);
            },
          ),
          child,
        ],
      );
      await show(tester, page(input()));
      await show(tester, page(input(of: other)));
      await show(tester, page(const SizedBox()));
      await tester.pump();
      expect(find.text('true false true false '), findsOneWidget);
    });

    testWidgets('goes with the view model and the node', (tester) async {
      final other = TestEditor('other');
      addTearDown(other.dispose);
      final [first, second] = [FocusNode(), FocusNode()];
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      await show(tester, input(focusNode: first));
      expect(focus, [true]);

      await show(tester, input(focusNode: first, of: other));
      expect(focus, [true, false]);
      await tester.sendKeyEvent(.arrowRight);
      expect(other.viewModel.selections, const [Selection(1, 2, 1, 2)]);
      expect(editor.viewModel.selections, const [Selection(1, 1, 1, 1)]);

      // The new node does not have it yet.
      await show(tester, input(focusNode: second));
      expect(focus, [true, false]);
      second.requestFocus();
      await tester.pump();
      expect(focus.last, isTrue);
      await show(tester, input());
      expect(focus.last, isFalse);
      // It is still that of the application.
      second.requestFocus();
      await tester.pump();
      expect(focus.last, isFalse);
    });
  });
}

class _Commands(super.editor) extends TestCommands {
  final List<String> typed = [];

  @override
  void type(String text) {
    typed.add(text);
    super.type(text);
  }
}

class _ViewEvents extends ViewEventHandler {
  final List<ViewEvent> events = [];

  @override
  void handleEvents(List<ViewEvent> events) => this.events.addAll(events);
}
