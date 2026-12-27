@TestOn('vm')
library;

import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/core_commands.dart';
import 'package:donaco/src/editor/common/view_model_event_dispatcher.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/controller/edit_context/editor_input.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';
import '../../../../support/test_input.dart';

class _Command(final FutureOr<void> Function() _run)
    extends SimpleEditorCommand {
  this : super('test');

  @override
  FutureOr<void> run(ICommandEditor editor, void arguments, String source) =>
      _run();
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
    FocusNode? focusNode,
    bool autofocus = true,
    TestEditor? of,
    ICommandDelegate? commands,
    Widget child = const SizedBox(),
  }) => EditorInput(
    editor: TestCommandEditor(of ?? editor),
    viewModel: (of ?? editor).viewModel,
    commands: commands ?? TestCommands(of ?? editor),
    keyBindings: keyBindings,
    onKeyEvent: onKeyEvent,
    focusNode: focusNode,
    autofocus: autofocus,
    child: child,
  );

  Future<void> show(WidgetTester tester, Widget widget) async {
    addTearDown(() => tester.pumpWidget(const SizedBox()));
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
      debugDefaultTargetPlatformOverride = .macOS;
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
      debugDefaultTargetPlatformOverride = null;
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

    testWidgets('is not taken without being asked for', (tester) async {
      await show(
        tester,
        EditorInput(
          editor: TestCommandEditor(editor),
          viewModel: editor.viewModel,
          commands: TestCommands(editor),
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
        _Owner(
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
    });

    testWidgets('has the commands of the present widget', (tester) async {
      final system = TestSystem(tester);
      final [first, second] = [_Commands(editor), _Commands(editor)];
      await show(tester, input(commands: first));
      await show(tester, input(commands: second));
      await system.type('x');
      expect(first.typed, isEmpty);
      expect(second.typed, ['x']);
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

/// A widget of an application that makes an editor and disposes of it.
class const _Owner({
  required final void Function() onDispose,
  required final Widget child,
}) extends StatefulWidget {
  @override
  State<_Owner> createState() => _OwnerState();
}

class _OwnerState extends State<_Owner> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
