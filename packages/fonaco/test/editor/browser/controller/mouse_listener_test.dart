@TestOn('vm')
library;

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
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
    Widget? above,
  }) => tester.pumpWidget(
    Directionality(
      textDirection: .ltr,
      child: Stack(
        children: [
          GestureDetector(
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
          ?above,
        ],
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

  Future<TestGesture> createMouse(WidgetTester tester, {int? buttons}) async {
    final mouse = await tester.createGesture(
      kind: .mouse,
      pointer: 7,
      buttons: buttons ?? kPrimaryMouseButton,
    );
    await mouse.addPointer(location: .zero);
    addTearDown(mouse.removePointer);
    return mouse;
  }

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
    expect(selection(), const Selection(1, 2, 1, 2));
    // Two at once are one after the other, and the second one ends the selection.
    editor.now += 1000;
    final both = await tester.startGesture(
      at(tester, 1, 5),
      kind: .mouse,
      buttons: kPrimaryMouseButton | kSecondaryMouseButton,
    );
    expect(selection(), const Selection(1, 5, 1, 5));
    expect(editor.view.mouse!.isActive, isFalse);
    await both.up();
    editor.now += 1000;
    await click(at(tester, 1, 2));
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

  group('what lies above the text', () {
    /// Something that only has a color, at the top of the right half of the editor,
    /// with a button under it.
    Future<void> showAbove(
      WidgetTester tester, {
      void Function()? onButton,
      void Function()? onAround,
      bool hasEditor = true,
    }) async {
      editor = TestEditor(
        List.filled(300, 'x' * 100).join('\n'),
        hasEditor: hasEditor,
      );
      addTearDown(editor.dispose);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      final view = editor.view;
      await tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: GestureDetector(
            behavior: .opaque,
            onTap: onAround,
            child: Center(
              child: SizedBox(
                width: 400,
                height: 240,
                child: Focus(
                  focusNode: focusNode,
                  child: MouseListener(
                    view: view,
                    scrollbars: const SizedBox(),
                    widgets: [
                      Stack(
                        children: [
                          const Positioned(
                            left: 200,
                            width: 200,
                            height: 50,
                            child: ColoredBox(color: Color(0xff00ff00)),
                          ),
                          Positioned(
                            left: 200,
                            top: 50,
                            width: 200,
                            height: 50,
                            child: GestureDetector(
                              behavior: .opaque,
                              onTap: onButton ?? () {},
                            ),
                          ),
                        ],
                      ),
                    ],
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      view.render();
    }

    Offset place(WidgetTester tester, double x, double y) =>
        tester.getTopLeft(find.byType(MouseListener)) + Offset(x, y);

    testWidgets('gets the mouse first, and the editor hears of the rest', (
      tester,
    ) async {
      var clicks = 0;
      await showAbove(tester, onButton: () => clicks++);
      final log = <String>[];
      void add(String name, MouseInput input) =>
          log.add('$name ${input.button?.name} ${input.x} ${input.y}');
      editor.view.mouse!.events
        ..onDown.listen((event) => add('down', event.input))
        ..onUp.listen((event) => add('up', event.input))
        ..onMove.listen((event) => add('move', event.input))
        ..onLeave.listen((input) => add('leave', input));
      for (final button in [
        kPrimaryMouseButton,
        kMiddleMouseButton,
        kSecondaryMouseButton,
      ]) {
        await tester.tapAt(
          place(tester, 300, 20),
          kind: .mouse,
          buttons: button,
        );
      }
      expect(log.where((it) => !it.startsWith('move')), [
        for (final name in ['left', 'middle', 'right']) ...[
          'down $name 300.0 20.0',
          'up $name 300.0 20.0',
        ],
      ]);
      log.clear();
      await tester.tapAt(place(tester, 300, 70), kind: .mouse);
      await tester.pump();
      expect(clicks, 1);
      expect(log.where((it) => it.startsWith('down')), isEmpty);
      expect(focusNode.hasFocus, isFalse);

      // Another mouse than that of the clicks
      final mouse = await tester.createGesture(kind: .mouse, pointer: 100);
      await mouse.moveTo(place(tester, 100, 20));
      log.clear();
      await mouse.moveTo(place(tester, 300, 20));
      await mouse.moveTo(place(tester, 300, 70));
      await mouse.moveTo(place(tester, 100, 70));
      await mouse.moveTo(place(tester, -5, 70));
      expect(log, [
        'move null 300.0 20.0',
        'move null 300.0 70.0',
        'move null 100.0 70.0',
        'leave null -5.0 70.0',
      ]);
      await mouse.removePointer();
    });

    testWidgets(
      'can be in front of the window, and tells the editor what it does '
      'not take',
      (tester) async {
        Future<void> show({
          required bool hasEditor,
          required List<Widget> inWindow,
        }) async {
          editor = TestEditor('one\ntwo', hasEditor: hasEditor);
          editor.view.overlayWidgets.add(OverlayWidget(overflowsEditor: true));
          addTearDown(editor.dispose);
          addTearDown(() => tester.pumpWidget(const SizedBox()));
          await tester.pumpWidget(
            Directionality(
              textDirection: .ltr,
              child: Overlay.wrap(
                child: Center(
                  child: SizedBox(
                    width: 400,
                    height: 240,
                    child: MouseListener(
                      view: editor.view,
                      scrollbars: const SizedBox(),
                      inWindow: inWindow,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ),
          );
          editor.view.render();
        }

        const box = Align(
          alignment: .topLeft,
          child: SizedBox(
            width: 40,
            height: 30,
            child: ColoredBox(color: Color(0xff00ff00)),
          ),
        );
        // The mouse goes from the text to the box without leaving the editor.
        await show(hasEditor: true, inWindow: const [box]);
        final log = <String>[];
        editor.view.mouse!.events
          ..onMove.listen((event) => log.add('move ${event.input.x}'))
          ..onLeave.listen((input) => log.add('leave ${input.x}'));
        final mouse = await tester.createGesture(kind: .mouse, pointer: 100);
        await mouse.addPointer(location: const Offset(300, 200));
        for (final place in const [
          Offset(301, 200),
          Offset(20, 10),
          Offset(21, 10),
          Offset(302, 200),
          Offset(20, 10),
          Offset(20, 90),
          Offset(20, 91),
        ]) {
          await mouse.moveTo(place);
        }
        expect(log, [
          'move 101.0',
          'move -180.0',
          'move -179.0',
          'move 102.0',
          'move -180.0',
          'leave -180.0',
        ]);
        await mouse.removePointer();

        for (final hasEditor in [true, false]) {
          await show(hasEditor: hasEditor, inWindow: const [box]);
          // In the corner of the window, far from the editor
          expect(tester.getTopLeft(find.byType(ColoredBox)), Offset.zero);
          final log = <String>[];
          void add(String name, MouseInput input) =>
              log.add('$name ${input.button?.name} ${input.x} ${input.y}');
          editor.view.mouse?.events
            ?..onDown.listen((event) => add('down', event.input))
            ..onUp.listen((event) => add('up', event.input));
          for (final button in [
            kPrimaryMouseButton,
            kMiddleMouseButton,
            kSecondaryMouseButton,
          ]) {
            await tester.tapAt(
              const Offset(20, 10),
              kind: .mouse,
              buttons: button,
            );
          }
          await tester.tapAt(const Offset(20, 10));
          expect(log, [
            if (hasEditor)
              for (final name in ['left', 'middle', 'right']) ...[
                'down $name -180.0 -170.0',
                'up $name -180.0 -170.0',
              ],
          ]);
        }
        await show(hasEditor: true, inWindow: const []);
        expect(find.byType(OverlayPortal), findsNothing);
      },
    );

    testWidgets('is no button for a screen reader because of the mouse', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await showAbove(tester);
      var buttons = 0;
      void visit(SemanticsNode node) {
        if (node.getSemanticsData().hasAction(.tap)) {
          buttons++;
        }
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(tester.getSemantics(find.byType(MouseListener)));
      // The one that is there
      expect(buttons, 1);
      semantics.dispose();
    });

    testWidgets('lets a finger scroll, and a tap there does nothing', (
      tester,
    ) async {
      await showAbove(tester);
      final before = selection();
      final finger = await tester.startGesture(place(tester, 300, 40));
      await finger.moveBy(const Offset(0, -30));
      await finger.moveBy(const Offset(0, -10));
      expect(editor.layout.currentScrollTop, 40);
      await finger.up();
      editor.layout.setScrollPosition(.immediate, scrollTop: 0);
      await tester.tapAt(place(tester, 300, 40));
      await tester.pump(const Duration(seconds: 1));
      expect(selection(), before);
      expect(focusNode.hasFocus, isFalse);
    });

    testWidgets('leaves a click to what is around a view without an editor', (
      tester,
    ) async {
      var clicks = 0;
      await showAbove(tester, onAround: () => clicks++, hasEditor: false);
      await tester.tapAt(place(tester, 300, 20), kind: .mouse);
      expect(clicks, 1);
      // With an editor it is a click on that.
      await showAbove(tester, onAround: () => clicks++);
      await tester.tapAt(place(tester, 300, 20), kind: .mouse);
      expect(clicks, 1);
    });
  });

  group('tells the application', () {
    /// What is told from now on.
    List<String> listen() {
      final log = <String>[];
      void add(String name, EditorMouseEvent event) =>
          log.add('$name ${event.input.button?.name} ${event.target.position}');
      editor.view.mouse!.events
        ..onDown.listen((event) => add('down', event))
        ..onUp.listen((event) => add('up', event))
        ..onMove.listen((event) => add('move', event))
        ..onContextMenu.listen((event) => add('menu', event))
        ..onLeave.listen((_) => log.add('leave'));
      return log;
    }

    testWidgets('what the mouse does', (tester) async {
      await show(tester, 'one two\nthree');
      final log = listen();
      final mouse = await createMouse(tester, buttons: kSecondaryMouseButton);
      await mouse.moveTo(at(tester, 1, 3));
      await mouse.down(at(tester, 1, 3));
      await mouse.moveTo(at(tester, 2, 3));
      await mouse.up();
      await mouse.moveTo(.zero);
      await mouse.moveTo(const Offset(1, 1));
      expect(log, [
        'move null (1,3)',
        'down right (1,3)',
        'menu right (1,3)',
        'move right (2,3)',
        'up right (2,3)',
        'leave',
      ]);
    });

    testWidgets('which button is let go', (tester) async {
      await show(tester, 'one two\nthree');
      final log = listen();
      final mouse = await createMouse(tester);
      final place = at(tester, 1, 3);
      Future<void> hold(int buttons) => mouse.updateWithCustomEvent(
        PointerMoveEvent(
          pointer: 7,
          kind: .mouse,
          position: place,
          buttons: buttons,
        ),
      );
      await mouse.moveTo(place);
      log.clear();
      await mouse.down(place);
      await hold(kPrimaryMouseButton | kSecondaryMouseButton);
      expect(editor.view.mouse!.isActive, isFalse);
      await hold(kSecondaryMouseButton);
      await mouse.up();
      expect(log, [
        'down left (1,3)',
        'down right (1,3)',
        'menu right (1,3)',
        'up left (1,3)',
        'up right (1,3)',
      ]);
    });

    testWidgets('that the mouse left for what covers the editor', (
      tester,
    ) async {
      await show(tester, 'one two\nthree');
      final log = listen();
      final place = corner(tester) + const Offset(200, 100);
      await showView(
        tester,
        editor,
        above: Positioned(
          left: place.dx,
          top: place.dy,
          width: 50,
          height: 50,
          child: const MouseRegion(child: SizedBox.expand()),
        ),
      );
      final mouse = await createMouse(tester);
      await mouse.down(at(tester, 1, 3));
      await mouse.moveTo(place + const Offset(20, 20));
      expect(log, ['down left (1,3)']);
      await mouse.up();
      await mouse.moveTo(place + const Offset(30, 20));
      expect(log.skip(1).map((it) => it.split(' ').first), ['up', 'leave']);
    });

    testWidgets('nothing of what the scrollbar takes', (tester) async {
      await show(
        tester,
        List.filled(300, 'one').join('\n'),
        options: EditorOptions(
          scrollbar: const EditorScrollbarOptions(vertical: .visible),
        ),
      );
      final log = listen();
      final mouse = await createMouse(tester);
      final place = corner(tester) + const Offset(395, 5);
      await mouse.down(place);
      await mouse.moveBy(const Offset(0, 50));
      expect(editor.layout.currentScrollTop, greaterThan(0));
      await mouse.up();
      expect(log, isEmpty);
      await mouse.moveBy(const Offset(0, 1));
      expect(log, hasLength(1));
      log.clear();
      await mouse.down(at(tester, 1, 2));
      await mouse.up();
      expect(log, ['down left (69,2)', 'up left (69,2)']);
    });

    for (final kind in const [
      PointerDeviceKind.mouse,
      PointerDeviceKind.trackpad,
    ]) {
      testWidgets('nothing of a second ${kind.name} while a button is held', (
        tester,
      ) async {
        await show(tester, 'one two three');
        final log = listen();
        final mouse = await createMouse(tester);
        await mouse.down(at(tester, 1, 3));
        await mouse.moveTo(at(tester, 1, 6));
        for (final place in [at(tester, 1, 9), Offset.zero]) {
          await tester.sendEventToBinding(
            PointerHoverEvent(kind: kind, device: 5, position: place),
          );
        }
        await mouse.moveTo(at(tester, 1, 8));
        expect(selection(), const Selection(1, 3, 1, 8));
        await mouse.up();
        await mouse.moveTo(at(tester, 1, 2));
        expect(log, ['down left (1,3)', 'up left (1,8)', 'move null (1,2)']);
      });
    }

    testWidgets('what a mouse does that rested when the view came', (
      tester,
    ) async {
      await show(tester, 'one two');
      final mouse = await createMouse(tester);
      await mouse.moveTo(at(tester, 1, 3));
      editor = TestEditor(
        'three',
        options: EditorOptions(
          minimap: const EditorMinimapOptions(enabled: false),
        ),
      );
      addTearDown(editor.dispose);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      await showView(tester, editor);
      final log = listen();
      await mouse.moveTo(at(tester, 1, 4));
      await mouse.moveTo(Offset.zero);
      expect(log, ['move null (1,4)', 'leave']);
    });

    testWidgets('nothing of a button that was pressed on the view before', (
      tester,
    ) async {
      await show(tester, 'one two');
      final mouse = await createMouse(tester);
      await mouse.down(at(tester, 1, 3));
      editor = TestEditor(
        'three',
        options: EditorOptions(
          minimap: const EditorMinimapOptions(enabled: false),
        ),
      );
      addTearDown(editor.dispose);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      await showView(tester, editor);
      final log = listen();
      final before = selection();
      await mouse.moveTo(Offset.zero);
      await mouse.moveTo(at(tester, 1, 5));
      await mouse.up();
      expect(log, isEmpty);
      expect(selection(), before);
      await mouse.down(at(tester, 1, 4));
      await mouse.up();
      expect(log, ['down left (1,4)', 'up left (1,4)']);
    });

    testWidgets('that the mouse has left, whatever mouse has come', (
      tester,
    ) async {
      await show(tester, 'one two');
      final log = listen();
      final mouse = await createMouse(tester);
      await mouse.down(at(tester, 1, 3));
      await mouse.moveTo(Offset.zero);
      await tester.sendEventToBinding(
        PointerHoverEvent(kind: .mouse, device: 5, position: at(tester, 1, 5)),
      );
      await mouse.up();
      expect(log.map((it) => it.split(' ').first), ['down', 'up', 'leave']);
    });

    testWidgets('no button that the editor does not know', (tester) async {
      await show(tester, 'one two');
      final log = listen();
      final mouse = await createMouse(tester, buttons: kBackMouseButton);
      final place = at(tester, 1, 3);
      await mouse.moveTo(place);
      log.clear();
      await mouse.down(place);
      await mouse.updateWithCustomEvent(
        PointerMoveEvent(
          pointer: 7,
          kind: .mouse,
          position: place,
          buttons: kBackMouseButton | kPrimaryMouseButton,
        ),
      );
      await mouse.up();
      expect(log, ['down left (1,3)', 'up left (1,3)']);
    });

    testWidgets('that the mouse has left when it is taken away', (
      tester,
    ) async {
      await show(tester, 'one two');
      final log = listen();
      final mouse = await createMouse(tester);
      await mouse.down(at(tester, 1, 3));
      await mouse.moveTo(Offset.zero);
      await mouse.cancel();
      expect(log, ['down left (1,3)', 'leave']);
      // The next press counts again.
      await tester.tapAt(at(tester, 1, 5), kind: .mouse, pointer: 9);
      expect(selection(), const Selection(1, 5, 1, 5));
    });

    testWidgets('of the next press also when somebody who hears it fails', (
      tester,
    ) async {
      await show(tester, 'one two');
      final before = errorHandler.unexpectedErrorHandler;
      addTearDown(() => errorHandler.unexpectedErrorHandler = before);
      errorHandler.unexpectedErrorHandler = Error.throwWithStackTrace;
      final failing = editor.view.mouse!.events.onUp.listen(
        (_) => throw StateError('of the application'),
      );
      await tester.tapAt(at(tester, 1, 3), kind: .mouse);
      expect(tester.takeException(), isStateError);
      failing.dispose();
      await tester.tapAt(at(tester, 1, 5), kind: .mouse, pointer: 9);
      expect(selection(), const Selection(1, 5, 1, 5));
    });
  });

  group('a mouse that rests', () {
    MouseCursor? cursor() =>
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);

    testWidgets('has the pointer of what has come under it', (tester) async {
      await show(tester, 'one two');
      final mouse = await createMouse(tester);
      final EditorLayoutInfo(:lineNumbersLeft, :lineNumbersWidth) =
          editor.view.layoutInfo;
      // On the number of the line
      final left = lineNumbersLeft + lineNumbersWidth - 4.0;
      await mouse.moveTo(corner(tester) + Offset(left, 12));
      await tester.pump();
      final beside = cursor();
      Future<void> showMargin({required bool isWide}) async {
        editor.configuration.updateOptions(
          EditorOptions(
            lineNumbers: isWide ? .on : .off,
            glyphMargin: isWide,
            folding: isWide,
          ),
        );
        editor.nextFrame();
        // One looks what is there, and the next one shows it.
        await tester.pump();
        await tester.pump();
      }

      for (var round = 0; round < 2; round++) {
        await showMargin(isWide: false);
        expect(editor.view.layoutInfo.contentLeft, lessThan(left));
        expect(cursor(), SystemMouseCursors.text);
        await showMargin(isWide: true);
        expect(cursor(), beside);
      }
      expect(beside, isNot(SystemMouseCursors.text));
    });

    testWidgets('leaves the view that has come meanwhile', (tester) async {
      await show(tester, 'one two');
      final mouse = await createMouse(tester);
      await mouse.moveTo(at(tester, 1, 3));
      editor = TestEditor('three');
      addTearDown(editor.dispose);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      await showView(tester, editor);
      var leaves = 0;
      addTearDown(
        editor.view.mouse!.events.onLeave.listen((_) => leaves++).dispose,
      );
      await mouse.moveTo(Offset.zero);
      expect(leaves, 1);
    });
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
        await second.moveTo(at(tester, 6, 6));
        await second.up();
        final third = await tester.startGesture(
          at(tester, 5, 5),
          kind: .mouse,
          pointer: 9,
        );
        await third.cancel();
        expect(selection(), last);
        expect(editor.view.mouse!.isActive, isTrue);
        await mouse.up();
      });
    });

    testWidgets('when it is taken away while a second mouse is held', (
      tester,
    ) async {
      await expectEnd(tester, (mouse) async {
        final second = await tester.startGesture(
          at(tester, 5, 5),
          kind: .mouse,
          pointer: 8,
        );
        await mouse.cancel();
        final last = selection();
        // That one pressed while another was held, and does nothing until it
        // presses again.
        await second.moveTo(at(tester, 6, 6));
        await second.up();
        expect(selection(), last);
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

  testWidgets('selects with a pen, as with the mouse', (tester) async {
    await showLong(tester);
    final pen = await tester.startGesture(at(tester, 1, 3), kind: .stylus);
    await pen.moveTo(at(tester, 2, 4));
    await pen.up();
    expect(selection(), const Selection(1, 3, 2, 4));
    expect(editor.layout.currentScrollTop, 0);
    final places = <Position?>[];
    editor.view.mouse!.events.onContextMenu.listen(
      (event) => places.add(event.target.position),
    );
    await tester.tapAt(
      at(tester, 3, 2),
      kind: .stylus,
      buttons: kStylusContact | kPrimaryStylusButton,
    );
    expect(places, const [Position(3, 2)]);
    expect(selection(), const Selection(1, 3, 2, 4));
  });

  testWidgets('keeps the clicks of any pen from what is around', (
    tester,
  ) async {
    await show(tester, 'one two');
    var clicks = 0;
    await showView(tester, editor, onTap: () => clicks++);
    for (final (column, kind) in [
      (3, PointerDeviceKind.stylus),
      (5, PointerDeviceKind.invertedStylus),
    ]) {
      await tester.tapAt(at(tester, 1, column), kind: kind);
      expect(selection(), Selection(1, column, 1, column));
      editor.now += 1000;
    }
    expect(clicks, 0);
  });

  testWidgets('tells that a pen has left when Flutter does not', (
    tester,
  ) async {
    await show(tester, 'one two');
    var count = 0;
    editor.view.mouse!.events.onLeave.listen((_) => count++);
    await tester.tapAt(at(tester, 1, 3), kind: .invertedStylus);
    expect(count, 1);
    final pen = await tester.startGesture(
      at(tester, 1, 3),
      kind: .invertedStylus,
    );
    await pen.cancel();
    expect(count, 2);
  });

  testWidgets('knows that a pen above the screen presses nothing', (
    tester,
  ) async {
    await show(tester, 'one two');
    final buttons = <MouseButton?>[];
    editor.view.mouse!.events.onMove.listen(
      (event) => buttons.add(event.input.button),
    );
    await tester.sendEventToBinding(
      PointerHoverEvent(kind: .stylus, position: at(tester, 1, 3)),
    );
    expect(buttons, [null]);
  });

  testWidgets('does not select with a finger', (tester) async {
    await showLong(tester);
    final before = selection();
    final finger = await tester.startGesture(at(tester, 1, 3));
    await finger.moveTo(at(tester, 1, 9));
    expect(editor.view.mouse!.isActive, isFalse);
    expect(selection(), before);
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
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
    await tester.pump();
    expect(focusNode.hasFocus, isFalse);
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

  group('The pointer', () {
    late TestGesture mouse;

    /// Two lines, with nothing below them.
    Future<void> showTwo(WidgetTester tester, [MouseStyle? style]) async {
      await show(tester, 'one\ntwo', options: EditorOptions(mouseStyle: style));
      mouse = await tester.createGesture(kind: .mouse, pointer: 1);
      await mouse.addPointer(location: Offset.zero);
    }

    MouseCursor? cursor() =>
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);

    Future<MouseCursor?> cursorAt(WidgetTester tester, Offset place) async {
      await mouse.moveTo(corner(tester) + place);
      await tester.pump();
      return cursor();
    }

    testWidgets('is that of text where a click in the margin goes into it', (
      tester,
    ) async {
      await showTwo(tester);
      final EditorLayoutInfo(:decorationsLeft, :contentLeft) =
          editor.view.layoutInfo;
      expect(decorationsLeft, lessThan(contentLeft - 2));
      for (final (place, expected) in [
        (Offset(contentLeft - 1, 30), SystemMouseCursors.text),
        (Offset(decorationsLeft + 1, 30), SystemMouseCursors.text),
        // On the numbers of the lines
        (Offset(decorationsLeft - 1, 30), SystemMouseCursors.basic),
        // Below the last line
        (Offset(contentLeft - 1, 100), SystemMouseCursors.basic),
        (Offset(contentLeft + 1, 100), SystemMouseCursors.text),
      ]) {
        expect(await cursorAt(tester, place), expected, reason: '$place');
      }
      await mouse.moveTo(corner(tester) + Offset(contentLeft - 1, 30));
      await mouse.down(corner(tester) + Offset(contentLeft - 1, 30));
      await mouse.up();
      expect(selection(), Selection.fromPositions(const Position(2, 1)));
    });

    testWidgets('is what the option says, but only on the text', (
      tester,
    ) async {
      for (final (style, expected) in [
        (MouseStyle.arrow, SystemMouseCursors.basic),
        (MouseStyle.copy, SystemMouseCursors.copy),
      ]) {
        await showTwo(tester, style);
        final EditorLayoutInfo(:contentLeft) = editor.view.layoutInfo;
        expect(await cursorAt(tester, Offset(contentLeft + 5, 30)), expected);
        expect(
          await cursorAt(tester, Offset(contentLeft - 1, 30)),
          SystemMouseCursors.basic,
        );
        expect(
          await cursorAt(tester, const Offset(395, 30)),
          SystemMouseCursors.basic,
        );
        await mouse.removePointer();
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('is that of the place where the button is let go', (
      tester,
    ) async {
      await showTwo(tester);
      final EditorLayoutInfo(:contentLeft) = editor.view.layoutInfo;
      final text = corner(tester) + Offset(contentLeft + 5, 30);
      final numbers = corner(tester) + const Offset(1, 30);
      await mouse.moveTo(text);
      await mouse.down(text);
      await mouse.moveTo(numbers);
      await tester.pump();
      expect(cursor(), SystemMouseCursors.text);
      await mouse.up();
      await tester.pump();
      expect(cursor(), SystemMouseCursors.basic);
    });

    testWidgets('is that of the place where a scrollbar is let go', (
      tester,
    ) async {
      await showLong(tester);
      editor.configuration.updateOptions(
        EditorOptions(
          scrollbar: const EditorScrollbarOptions(vertical: .visible),
        ),
      );
      await tester.pump();
      mouse = await tester.createGesture(kind: .mouse, pointer: 1);
      await mouse.addPointer(location: Offset.zero);
      expect(
        await cursorAt(tester, const Offset(395, 5)),
        SystemMouseCursors.basic,
      );
      await mouse.down(corner(tester) + const Offset(395, 5));
      expect(
        await cursorAt(tester, const Offset(200, 5)),
        SystemMouseCursors.basic,
      );
      await mouse.up();
      await tester.pump();
      expect(cursor(), SystemMouseCursors.text);
    });

    testWidgets('asks nothing of an editor that ends with the button', (
      tester,
    ) async {
      final other = TestEditor('one\ntwo');
      await showView(tester, other);
      final EditorLayoutInfo(:contentLeft) = other.view.layoutInfo;
      other.view.mouse!.events.onUp.listen((_) => other.dispose());
      final mouse = await tester.startGesture(
        corner(tester) + Offset(contentLeft + 5, 30),
        kind: .mouse,
      );
      await mouse.moveTo(corner(tester) + Offset(contentLeft - 1, 30));
      await mouse.up();
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });

    testWidgets('is not that of text when a view without a mouse comes', (
      tester,
    ) async {
      await showTwo(tester);
      final EditorLayoutInfo(:contentLeft) = editor.view.layoutInfo;
      await mouse.moveTo(corner(tester) + Offset(contentLeft + 5, 30));
      await tester.pump();
      expect(cursor(), SystemMouseCursors.text);
      final other = TestEditor('one', hasEditor: false);
      addTearDown(other.dispose);
      await showView(tester, other);
      await tester.pump();
      expect(cursor(), SystemMouseCursors.basic);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('needs no frame between the text and the margin beside it', (
      tester,
    ) async {
      await showLong(tester);
      mouse = await tester.createGesture(kind: .mouse, pointer: 1);
      await mouse.addPointer(location: Offset.zero);
      final EditorLayoutInfo(:contentLeft) = editor.view.layoutInfo;
      await mouse.moveTo(corner(tester) + Offset(contentLeft + 5, 30));
      await tester.pumpAndSettle();
      await mouse.moveTo(corner(tester) + Offset(contentLeft - 1, 30));
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(cursor(), SystemMouseCursors.text);
    });

    testWidgets('is that of what is around the editor only beside the text', (
      tester,
    ) async {
      await showTwo(tester, .arrow);
      await tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: EditorViewport(
              view: editor.view,
              configuration: editor.configuration,
            ),
          ),
        ),
      );
      final EditorLayoutInfo(:contentLeft) = editor.view.layoutInfo;
      expect(
        await cursorAt(tester, Offset(contentLeft + 5, 30)),
        SystemMouseCursors.basic,
      );
      expect(
        await cursorAt(tester, Offset(contentLeft - 1, 30)),
        SystemMouseCursors.click,
      );
    });

    testWidgets('changes with the option under a mouse that rests', (
      tester,
    ) async {
      await showTwo(tester);
      final EditorLayoutInfo(:contentLeft) = editor.view.layoutInfo;
      expect(
        await cursorAt(tester, Offset(contentLeft + 5, 30)),
        SystemMouseCursors.text,
      );
      for (final (style, expected) in [
        (MouseStyle.copy, SystemMouseCursors.copy),
        (MouseStyle.arrow, SystemMouseCursors.basic),
        (MouseStyle.text, SystemMouseCursors.text),
      ]) {
        editor.configuration.updateOptions(EditorOptions(mouseStyle: style));
        await tester.pump();
        expect(cursor(), expected);
      }
    });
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
