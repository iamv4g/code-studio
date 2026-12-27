@TestOn('vm')
library;

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart' show MouseInput;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/controller/mouse_listener.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';

import '../../../support/test_editor.dart';
import '../../../support/test_font.dart';

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  final focusNode = FocusNode();
  tearDownAll(focusNode.dispose);

  Future<void> showView(
    WidgetTester tester,
    TestEditor editor, {
    Alignment alignment = .center,
    void Function()? onTap,
    void Function()? onSecondaryTap,
  }) => tester.pumpWidget(
    Directionality(
      textDirection: .ltr,
      child: GestureDetector(
        behavior: .opaque,
        onTap: onTap ?? () {},
        onSecondaryTap: onSecondaryTap,
        child: Align(
          alignment: alignment,
          child: SizedBox(
            width: 400,
            height: 240,
            child: Focus(
              focusNode: focusNode,
              child: EditorViewport(
                view: editor.view,
                configuration: editor.configuration,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// Shows an editor of 400 by 240 pixels in the middle of the window. Its frames
  /// come when a test asks for them.
  Future<void> show(
    WidgetTester tester,
    String text, {
    EditorOptions? options,
  }) async {
    editor = TestEditor(
      text,
      options: EditorOptions(
        minimap: const EditorMinimapOptions(enabled: false),
      ).updatedWith(options ?? EditorOptions()),
    );
    addTearDown(editor.dispose);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await showView(tester, editor);
  }

  /// Without scrollbars, which ask for frames of their own to appear and to go.
  Future<void> showLong(WidgetTester tester) => show(
    tester,
    List.filled(300, 'x' * 100).join('\n'),
    options: EditorOptions(
      scrollbar: const EditorScrollbarOptions(
        vertical: .hidden,
        horizontal: .hidden,
      ),
    ),
  );

  Offset corner(WidgetTester tester) =>
      tester.getTopLeft(find.byType(EditorViewport));

  /// The place on the screen in front of a character of a line in view.
  Offset at(WidgetTester tester, int line, int column) =>
      corner(tester) +
      Offset(
        editor.view.layoutInfo.contentLeft + (column - 1) * 12.0 + 2,
        line * 24.0 - 12,
      );

  Selection selection() => editor.viewModel.selections.first;

  void setSystem(OperatingSystem system) {
    final before = operatingSystem;
    addTearDown(() => operatingSystem = before);
    operatingSystem = system;
  }

  testWidgets('selects while the button is held', (tester) async {
    await show(tester, 'one two\nthree');
    final mouse = await tester.startGesture(
      at(tester, 1, 3),
      kind: .mouse,
      buttons: kPrimaryMouseButton,
    );
    expect(selection(), const Selection(1, 3, 1, 3));
    await tester.pump();
    expect(focusNode.hasFocus, isTrue);
    await mouse.moveTo(at(tester, 2, 4));
    expect(selection(), const Selection(1, 3, 2, 4));
    await mouse.up();
    expect(editor.view.mouse!.isActive, isFalse);
    await mouse.moveTo(at(tester, 1, 1));
    expect(selection(), const Selection(1, 3, 2, 4));
  });

  testWidgets('knows the buttons and the keys', (tester) async {
    await show(tester, 'one two\nthree');
    Future<void> click(Offset place, {int buttons = kPrimaryMouseButton}) =>
        tester.tapAt(place, kind: .mouse, buttons: buttons);

    await click(at(tester, 1, 2));
    await click(at(tester, 1, 5), buttons: kSecondaryMouseButton);
    await click(
      at(tester, 1, 5),
      buttons: kPrimaryMouseButton | kSecondaryMouseButton,
    );
    expect(selection(), const Selection(1, 2, 1, 2));
    editor.now += 1000;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await click(at(tester, 1, 5));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(selection(), const Selection(1, 2, 1, 5));
    editor.now += 1000;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await click(at(tester, 2, 3));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(editor.viewModel.selections, const [
      Selection(1, 2, 1, 5),
      Selection(2, 3, 2, 3),
    ]);
    // On another place than the text it takes no focus.
    focusNode.unfocus();
    await tester.pump();
    await click(corner(tester) + const Offset(1, 5));
    await tester.pump();
    expect(focusNode.hasFocus, isFalse);
  });

  for (final (system, key) in [
    (OperatingSystem.linux, LogicalKeyboardKey.controlLeft),
    (OperatingSystem.macintosh, LogicalKeyboardKey.metaLeft),
  ]) {
    testWidgets('adds a cursor with ${key.debugName}', (tester) async {
      setSystem(system);
      await show(
        tester,
        'one two',
        options: EditorOptions(multiCursorModifier: .ctrlCmd),
      );
      await tester.tapAt(at(tester, 1, 2), kind: .mouse);
      editor.now += 1000;
      await tester.sendKeyDownEvent(key);
      await tester.tapAt(at(tester, 1, 5), kind: .mouse);
      await tester.sendKeyUpEvent(key);
      expect(editor.viewModel.selections, hasLength(2));
    });
  }

  testWidgets('selects columns with the middle button', (tester) async {
    // Linux pastes with it.
    setSystem(.macintosh);
    await show(tester, 'one two\nthree');
    final mouse = await tester.startGesture(
      at(tester, 1, 2),
      kind: .mouse,
      buttons: kMiddleMouseButton,
    );
    await mouse.moveTo(at(tester, 2, 4));
    await mouse.up();
    expect(editor.viewModel.selections, const [
      Selection(1, 2, 1, 4),
      Selection(2, 2, 2, 4),
    ]);
  });

  testWidgets('counts the clicks', (tester) async {
    await show(tester, 'one two\nthree');
    final expected = [
      const Selection(1, 6, 1, 6),
      const Selection(1, 5, 1, 8),
      const Selection(1, 1, 2, 1),
      const Selection(1, 1, 2, 6),
    ];
    for (final it in expected) {
      await tester.tapAt(at(tester, 1, 6), kind: .mouse);
      editor.now += 100;
      expect(selection(), it);
    }
  });

  testWidgets('scrolls while it is held outside', (tester) async {
    await showLong(tester);
    final mouse = await tester.startGesture(at(tester, 2, 3), kind: .mouse);
    await mouse.moveTo(corner(tester) + const Offset(100, 250));
    editor
      ..nextFrame()
      ..nextFrame();
    await tester.pump();
    expect(editor.layout.currentScrollTop, greaterThan(0));
    expect(selection().positionLineNumber, greaterThan(9));
    expect(editor.isWaitingForFrame, isTrue);
    await mouse.up();
    expect(editor.isWaitingForFrame, isFalse);
  });

  group('ends, without a frame or a listener that stays,', () {
    /// Drags out of the view, so that it scrolls, and expects that [end] stops it.
    Future<void> expectEnd(
      WidgetTester tester,
      Future<void> Function(TestGesture mouse) end,
    ) async {
      var listeners = 0;
      void count(ObjectEvent event) {
        if (event.object is AppLifecycleListener) {
          listeners += event is ObjectCreated ? 1 : -1;
        }
      }

      FlutterMemoryAllocations.instance.addListener(count);
      addTearDown(
        () => FlutterMemoryAllocations.instance.removeListener(count),
      );
      await showLong(tester);
      final mouse = await tester.startGesture(
        at(tester, 2, 3),
        kind: .mouse,
        pointer: 7,
      );
      expect(listeners, 1);
      await mouse.moveTo(corner(tester) + const Offset(100, 250));
      editor.nextFrame();
      expect(editor.isWaitingForFrame, isTrue);
      await end(mouse);
      expect(listeners, 0);
      expect(editor.view.mouse!.isActive, isFalse);
      expect(editor.isWaitingForFrame, isFalse);
      final last = selection();
      await mouse.moveTo(corner(tester) + const Offset(100, 5));
      expect(selection(), last);
      // Nobody hears the keys any more, who would end this one.
      editor.view.mouse!.onMouseDown(
        const MouseInput(x: 200, y: 50, button: .left),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(editor.view.mouse!.isActive, isTrue);
      editor.view.mouse!.stop();
    }

    testWidgets('when the button is let go outside of the view', (
      tester,
    ) async {
      await expectEnd(tester, (mouse) => mouse.up());
    });

    testWidgets('when the system takes the mouse away', (tester) async {
      await expectEnd(tester, (mouse) => mouse.cancel());
    });

    testWidgets('when the window loses the focus', (tester) async {
      await expectEnd(tester, (_) async {
        tester.binding.handleAppLifecycleStateChanged(.inactive);
      });
      tester.binding.handleAppLifecycleStateChanged(.resumed);
    });

    testWidgets('when a key is pressed that changes nothing about it', (
      tester,
    ) async {
      await expectEnd(tester, (_) async {
        for (final key in [
          LogicalKeyboardKey.shiftLeft,
          LogicalKeyboardKey.controlLeft,
          LogicalKeyboardKey.altLeft,
          LogicalKeyboardKey.metaLeft,
          LogicalKeyboardKey.fn,
        ]) {
          await tester.sendKeyEvent(key);
          expect(editor.view.mouse!.isActive, isTrue, reason: key.debugName);
        }
        // Others get it too.
        final isTaken = await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        expect(isTaken, isFalse);
      });
    });

    testWidgets('when Caps Lock is pressed', (tester) async {
      await expectEnd(
        tester,
        (_) => tester.sendKeyEvent(LogicalKeyboardKey.capsLock),
      );
    });

    testWidgets('when a key goes on that was held before', (tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
      await expectEnd(
        tester,
        (_) => tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyA),
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
    });

    testWidgets('when a key is pressed again that was held before', (
      tester,
    ) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
      await expectEnd(tester, (_) async {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
        expect(editor.view.mouse!.isActive, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      });
    });

    testWidgets('when the button is let go, whatever a second mouse did', (
      tester,
    ) async {
      await expectEnd(tester, (mouse) async {
        final last = selection();
        final second = await tester.startGesture(
          at(tester, 5, 5),
          kind: .mouse,
          pointer: 8,
        );
        await second.up();
        expect(selection(), last);
        expect(editor.view.mouse!.isActive, isTrue);
        await mouse.up();
      });
    });

    testWidgets('when another button is pressed too', (tester) async {
      await expectEnd(
        tester,
        (mouse) => mouse.updateWithCustomEvent(
          PointerMoveEvent(
            pointer: 7,
            kind: .mouse,
            position: corner(tester) + const Offset(100, 251),
            buttons: kPrimaryMouseButton | kSecondaryMouseButton,
          ),
        ),
      );
    });

    testWidgets('when the view is hidden', (tester) async {
      await expectEnd(tester, (mouse) async {
        editor.view.isShown = false;
        expect(editor.isWaitingForFrame, isFalse);
        await mouse.moveBy(const Offset(1, 0));
      });
    });

    testWidgets('when another view takes its place', (tester) async {
      final other = TestEditor('one');
      addTearDown(other.dispose);
      await expectEnd(tester, (_) => showView(tester, other));
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('selects where the mouse is when the editor moves', (
    tester,
  ) async {
    await show(tester, 'one two three four five');
    final mouse = await tester.startGesture(at(tester, 1, 3), kind: .mouse);
    await showView(tester, editor, alignment: .topLeft);
    await mouse.moveTo(at(tester, 1, 8));
    expect(selection(), const Selection(1, 3, 1, 8));
    await mouse.up();
  });

  testWidgets('keeps the focus from what is around it', (tester) async {
    await show(tester, 'one two');
    var clicks = 0;
    await showView(tester, editor, onTap: () => clicks++);
    await tester.tapAt(at(tester, 1, 3), kind: .mouse);
    await tester.pump();
    expect(clicks, 0);
    expect(focusNode.hasFocus, isTrue);
    await tester.tapAt(Offset.zero, kind: .mouse);
    expect(clicks, 1);
    // The focus alone builds nothing anew.
    final rebuilt = <Widget>[];
    debugOnRebuildDirtyWidget = (element, _) => rebuilt.add(element.widget);
    focusNode.unfocus();
    // The first one only lets the focus go.
    await tester.pump();
    await tester.pump();
    debugOnRebuildDirtyWidget = null;
    expect(rebuilt.whereType<MouseListener>(), isEmpty);
  });

  testWidgets('leaves the text to a finger', (tester) async {
    await show(tester, 'one two');
    var clicks = 0;
    await showView(tester, editor, onTap: () => clicks++);
    final before = selection();
    await tester.tapAt(at(tester, 1, 3));
    expect(selection(), before);
    expect(clicks, 1);
  });

  testWidgets('leaves the right button to what is around it', (tester) async {
    await show(tester, 'one two');
    var menus = 0;
    await showView(tester, editor, onSecondaryTap: () => menus++);
    await tester.tapAt(
      at(tester, 1, 3),
      kind: .mouse,
      buttons: kSecondaryMouseButton,
    );
    expect(menus, 1);
  });

  testWidgets('leaves the mouse alone on a view without an editor', (
    tester,
  ) async {
    editor = TestEditor('one two', hasEditor: false);
    addTearDown(editor.dispose);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    var clicks = 0;
    await showView(tester, editor, onTap: () => clicks++);
    await tester.tapAt(at(tester, 1, 3), kind: .mouse);
    expect(clicks, 1);
    final mouse = await tester.createGesture(kind: .mouse, pointer: 9);
    await mouse.moveTo(at(tester, 1, 4));
    await tester.pump();
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.basic,
    );
  });

  testWidgets('leaves nothing behind when the view is taken away', (
    tester,
  ) async {
    await showLong(tester);
    final mouse = await tester.startGesture(at(tester, 2, 3), kind: .mouse);
    await mouse.moveTo(corner(tester) + const Offset(100, 250));
    expect(editor.isWaitingForFrame, isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(editor.view.mouse!.isActive, isFalse);
    expect(editor.isWaitingForFrame, isFalse);
    await mouse.moveTo(Offset.zero);
    await mouse.up();
  });

  testWidgets('shows the pointer that belongs to the place', (tester) async {
    await show(tester, List.filled(30, 'one').join('\n'));
    final mouse = await tester.createGesture(kind: .mouse, pointer: 1);
    await mouse.addPointer(location: Offset.zero);
    Future<MouseCursor?> cursorAt(Offset place) async {
      await mouse.moveTo(place);
      await tester.pump();
      return RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
    }

    expect(await cursorAt(at(tester, 1, 2)), SystemMouseCursors.text);
    expect(
      await cursorAt(corner(tester) + const Offset(1, 5)),
      SystemMouseCursors.basic,
    );
    expect(await cursorAt(at(tester, 1, 20)), SystemMouseCursors.text);
    // The first pixel of the text
    final EditorLayoutInfo(:contentLeft) = editor.view.layoutInfo;
    expect(
      await cursorAt(corner(tester) + Offset(contentLeft + 0.0, 5)),
      SystemMouseCursors.text,
    );
    // The scrollbar is there as soon as the mouse is on it.
    expect(
      await cursorAt(corner(tester) + const Offset(395, 5)),
      SystemMouseCursors.basic,
    );
  });

  testWidgets('needs no frame for a mouse that only moves', (tester) async {
    await showLong(tester);
    final mouse = await tester.createGesture(kind: .mouse, pointer: 1);
    await mouse.addPointer(location: at(tester, 1, 1));
    await tester.pumpAndSettle();
    for (var column = 1; column < 12; column++) {
      await mouse.moveTo(at(tester, column % 5 + 1, column));
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(editor.isWaitingForFrame, isFalse);
    }
  });
}
