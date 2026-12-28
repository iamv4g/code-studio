@TestOn('vm')
library;

import 'package:donaco/donaco.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/controller/touch_listener.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';

import '../../../support/test_editor.dart';
import '../../../support/test_font.dart';

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  final focusNode = FocusNode();
  tearDownAll(focusNode.dispose);

  Future<void> show(
    WidgetTester tester, {
    EditorOptions? options,
    double touchSlop = kTouchSlop,
    bool hasEditor = true,
    Widget Function(Widget editor)? around,
  }) async {
    editor = TestEditor(
      List.filled(300, 'one two ${'x' * 100}').join('\n'),
      hasEditor: hasEditor,
      options: EditorOptions(
        minimap: const EditorMinimapOptions(enabled: false),
      ).updatedWith(options ?? EditorOptions()),
    );
    addTearDown(editor.dispose);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    final child = SizedBox(
      width: 400,
      height: 240,
      child: Focus(
        focusNode: focusNode,
        child: EditorViewport(
          view: editor.view,
          configuration: editor.configuration,
        ),
      ),
    );
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(
          gestureSettings: DeviceGestureSettings(touchSlop: touchSlop),
        ),
        child: Directionality(
          textDirection: .ltr,
          child: Align(
            alignment: .topLeft,
            child: around == null ? child : around(child),
          ),
        ),
      ),
    );
  }

  /// In front of a character of a line in view.
  Offset at(int line, int column) => Offset(
    editor.view.layoutInfo.contentLeft + (column - 1) * 12.0 + 2,
    line * 24.0 - 12,
  );

  Selection selection() => editor.viewModel.selections.first;
  (int, int) place() =>
      (editor.layout.currentScrollLeft, editor.layout.currentScrollTop);

  testWidgets('only scrolls a view without an editor', (tester) async {
    final heard = <String>[];
    await show(
      tester,
      hasEditor: false,
      around: (child) => GestureDetector(
        onTap: () => heard.add('tap'),
        onLongPress: () => heard.add('long press'),
        child: child,
      ),
    );
    await tester.tapAt(at(1, 3));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await tester.longPressAt(at(1, 3));
    expect(heard, ['tap', 'long press']);
    await tester.dragFrom(at(5, 3), const Offset(0, -60));
    expect(editor.layout.currentScrollTop, greaterThan(0));
    editor.view.isShown = false;
  });

  testWidgets('puts the cursor where a finger taps', (tester) async {
    await show(tester);
    await tester.tapAt(at(2, 6));
    await tester.pump();
    expect(selection(), const Selection(2, 6, 2, 6));
    expect(focusNode.hasFocus, isTrue);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(at(2, 6));
    expect(selection(), const Selection(2, 5, 2, 8));
    await tester.pump(const Duration(seconds: 1));
    await tester.tapAt(at(2, 6));
    expect(selection(), const Selection(2, 6, 2, 6));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('scrolls with a finger and selects nothing', (tester) async {
    await show(tester);
    final before = selection();
    final finger = await tester.startGesture(at(8, 10));
    await finger.moveBy(const Offset(0, -20));
    await finger.moveBy(const Offset(-15, -60));
    expect(place(), (15, 80));
    await finger.moveBy(const Offset(0, 25));
    expect(place(), (15, 55));
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
    expect(selection(), before);
    expect(focusNode.hasFocus, isFalse);
  });

  testWidgets('goes on after a finger, until the next one', (tester) async {
    await show(tester);
    await tester.flingFrom(at(8, 10), const Offset(0, -100), 1000);
    expect(editor.view.wheel.isGoingOn, isTrue);
    editor.nextFrame();
    final before = selection();
    await tester.tapAt(at(2, 6));
    expect(editor.view.wheel.isGoingOn, isFalse);
    expect(selection(), before, reason: 'the tap only stops it');
    await tester.pump(const Duration(seconds: 1));
    await tester.tapAt(at(2, 6));
    expect(selection(), isNot(before));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('leaves a finger on a scrollbar to that', (tester) async {
    await show(
      tester,
      options: EditorOptions(
        scrollbar: const EditorScrollbarOptions(vertical: .visible),
      ),
    );
    final before = selection();
    final x = editor.view.layoutInfo.width - 5.0;
    await tester.tapAt(Offset(x, 5));
    expect(selection(), before);
    await tester.pump(const Duration(seconds: 1));
    final finger = await tester.startGesture(Offset(x, 5));
    for (var i = 0; i < 3; i++) {
      await finger.moveBy(
        const Offset(0, 25),
        timeStamp: Duration(milliseconds: 10 * i),
      );
    }
    final (_, top) = place();
    // A quarter of the way.
    expect(top, greaterThan(1500));
    await finger.up(timeStamp: const Duration(milliseconds: 40));
    expect(editor.view.wheel.isGoingOn, isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('asks for the menu when a finger is held', (tester) async {
    await show(tester);
    final places = <Position?>[];
    editor.view.mouse!.events.onContextMenu.listen(
      (event) => places.add(event.target.position),
    );
    final before = selection();
    final finger = await tester.startGesture(at(3, 4));
    await tester.pump(const Duration(milliseconds: 400));
    expect(places, isEmpty);
    await tester.pump(const Duration(milliseconds: 200));
    expect(places, const [Position(3, 4)]);
    await finger.up();
    expect(selection(), before);
  });

  /// Moves by [step] so often.
  Future<void> moveSlowly(TestGesture finger, Offset step, int count) async {
    for (var i = 0; i < count; i++) {
      await finger.moveBy(step);
    }
  }

  testWidgets('keeps the text under a slow finger', (tester) async {
    await show(tester);
    final finger = await tester.startGesture(at(9, 10));
    await moveSlowly(finger, const Offset(0, -5), 3);
    expect(place(), (0, 0));
    await moveSlowly(finger, const Offset(0, -5), 17);
    expect(place(), (0, 100));
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('waits as long as the device wants', (tester) async {
    await show(tester, touchSlop: 40);
    final finger = await tester.startGesture(at(9, 10));
    await moveSlowly(finger, const Offset(0, -5), 7);
    expect(place(), (0, 0));
    await moveSlowly(finger, const Offset(0, -5), 3);
    expect(place(), (0, 50));
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('scrolls before a list around it', (tester) async {
    final list = ScrollController();
    addTearDown(list.dispose);
    await show(
      tester,
      around: (editor) => ListView(
        controller: list,
        children: [editor, const SizedBox(height: 2000)],
      ),
    );
    final finger = await tester.startGesture(at(9, 10));
    await moveSlowly(finger, const Offset(0, -5), 20);
    expect(place(), (0, 100));
    expect(list.offset, 0);
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('scrolls with a finger that rests before', (tester) async {
    await show(tester);
    final finger = await tester.startGesture(at(9, 10));
    await tester.pump(const Duration(milliseconds: 600));
    await finger.moveBy(const Offset(3, -4));
    // Just as far as a tap may go.
    await finger.moveBy(const Offset(-3, -14));
    expect(place(), (0, 0));
    await finger.moveBy(const Offset(3, 14));
    await moveSlowly(finger, const Offset(0, -10), 5);
    expect(place(), (0, 54));
    await finger.moveBy(const Offset(0, 50));
    expect(place(), (0, 4));
    await finger.up();
    expect(editor.view.wheel.isGoingOn, isFalse);
  });

  testWidgets('does not count the tap that stops the text', (tester) async {
    await show(tester);
    await tester.flingFrom(at(8, 10), const Offset(0, -100), 1000);
    editor.nextFrame();
    await tester.tapAt(at(2, 6));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(at(2, 6));
    expect(selection().isEmpty, isTrue);
    expect(selection().positionColumn, 6);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(at(2, 6));
    expect(selection().isEmpty, isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('does not go on when the view is hidden', (tester) async {
    await show(tester);
    final finger = await tester.startGesture(at(9, 10));
    for (var i = 1; i < 6; i++) {
      await finger.moveBy(
        const Offset(0, -20),
        timeStamp: Duration(milliseconds: 10 * i),
      );
    }
    editor.view.isShown = false;
    await finger.up(timeStamp: const Duration(milliseconds: 60));
    expect(editor.view.wheel.isGoingOn, isFalse);
    expect(editor.isWaitingForFrame, isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('lets a finger move the slider as the mouse does', (
    tester,
  ) async {
    await show(
      tester,
      options: EditorOptions(
        scrollbar: const EditorScrollbarOptions(vertical: .visible),
      ),
    );
    final log = <String>[];
    editor.view.mouse!.events
      ..onDown.listen((_) => log.add('down'))
      ..onUp.listen((_) => log.add('up'))
      ..onContextMenu.listen((_) => log.add('menu'));
    final bar = Offset(editor.view.layoutInfo.width - 5.0, 5);
    await tester.tapAt(bar);
    await tester.pump(const Duration(seconds: 1));
    final held = await tester.startGesture(bar);
    await tester.pump(const Duration(seconds: 1));
    await held.up();
    expect(log, isEmpty);

    // The slider follows the finger as it follows the mouse.
    Future<List<(int, int)>> drag(PointerDeviceKind kind) async {
      editor.view.wheel.stop();
      editor.layout.setScrollPosition(.immediate, scrollTop: 0, scrollLeft: 0);
      final pointer = await tester.startGesture(bar, kind: kind);
      final places = <(int, int)>[];
      for (var i = 0; i < 10; i++) {
        await pointer.moveBy(const Offset(-1, 5));
        places.add(place());
      }
      await pointer.up();
      await tester.pump(const Duration(seconds: 1));
      return places..add(place());
    }

    final places = await drag(.touch);
    expect(places.last.$2, greaterThan(100));
    expect(places, await drag(.mouse));
  });

  testWidgets('begins anew after a tap that stopped the text', (tester) async {
    await show(tester);
    await tester.flingFrom(at(8, 10), const Offset(0, -100), 1000);
    editor.nextFrame();
    await tester.tapAt(at(2, 6));
    await tester.pump(const Duration(seconds: 1));
    await tester.tapAt(at(2, 6));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(at(2, 6));
    expect(selection().isEmpty, isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('begins anew with each finger that rests', (tester) async {
    await show(tester);
    for (final expected in [50, 100]) {
      final finger = await tester.startGesture(at(9, 10));
      await tester.pump(const Duration(milliseconds: 600));
      await finger.moveBy(const Offset(0, -5));
      expect(place(), (0, expected - 50));
      await finger.moveBy(const Offset(0, -45));
      expect(place(), (0, expected));
      await finger.up();
      editor.view.wheel.stop();
    }
  });

  testWidgets('goes on with a finger that comes back to where it rested', (
    tester,
  ) async {
    await show(tester);
    final finger = await tester.startGesture(at(9, 10));
    await tester.pump(const Duration(seconds: 1));
    await finger.moveBy(const Offset(0, -50));
    await finger.moveBy(const Offset(0, 50));
    expect(place(), (0, 0));
    // A second finger does not scroll beside it.
    final second = await tester.startGesture(at(9, 5), pointer: 20);
    await moveSlowly(second, const Offset(0, -25), 2);
    await second.up();
    expect(place(), (0, 0));
    await finger.moveBy(const Offset(0, -5));
    expect(place(), (0, 5));
    await finger.up();
    editor.view.wheel.stop();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('goes on after a finger that is let go where it rested', (
    tester,
  ) async {
    await show(tester);
    final finger = await tester.startGesture(at(5, 10));
    await tester.pump(const Duration(seconds: 1));
    for (final (i, y) in const [40.0, 0.0, -20.0, -20.0].indexed) {
      await finger.moveBy(
        Offset(0, y),
        timeStamp: Duration(milliseconds: 1010 + 10 * i),
      );
    }
    await finger.up(timeStamp: const Duration(milliseconds: 1050));
    expect(editor.view.wheel.isGoingOn, isTrue);
    editor.view.wheel.stop();
  });

  testWidgets('goes on after a finger that rests before', (tester) async {
    await show(tester);
    for (final (step, goesOn) in [(-20.0, true), (-3.0, false)]) {
      final finger = await tester.startGesture(at(9, 10));
      await tester.pump(const Duration(milliseconds: 600));
      for (var i = 1; i < 6; i++) {
        await finger.moveBy(
          Offset(0, step),
          timeStamp: Duration(milliseconds: 600 + 10 * i),
        );
      }
      await finger.up(timeStamp: const Duration(milliseconds: 660));
      expect(editor.view.wheel.isGoingOn, goesOn);
      editor.view.wheel.stop();
    }
  });

  testWidgets('goes on with the first finger when a second one comes', (
    tester,
  ) async {
    await show(
      tester,
      options: EditorOptions(
        scrollbar: const EditorScrollbarOptions(vertical: .visible),
      ),
    );
    final first = await tester.startGesture(at(9, 10));
    await moveSlowly(first, const Offset(0, -10), 3);
    final bar = Offset(editor.view.layoutInfo.width - 5.0, 5);
    final second = await tester.startGesture(bar, pointer: 20);
    await second.up();
    final (_, before) = place();
    await moveSlowly(first, const Offset(0, -10), 3);
    expect(place(), (0, before + 30));
    await first.up();
    editor.view.wheel.stop();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('scrolls with one finger when a second one moves too', (
    tester,
  ) async {
    await show(tester);
    final first = await tester.startGesture(at(9, 10));
    await tester.pump(const Duration(seconds: 1));
    await moveSlowly(first, const Offset(0, -25), 2);
    expect(place(), (0, 50));
    final second = await tester.startGesture(at(9, 5), pointer: 20);
    await moveSlowly(second, const Offset(0, -25), 2);
    await second.up();
    expect(place(), (0, 50));
    expect(editor.view.wheel.isGoingOn, isFalse);
    // After one that the system takes away the next one scrolls again.
    await first.cancel();
    final next = await tester.startGesture(at(9, 5), pointer: 21);
    await moveSlowly(next, const Offset(0, -25), 2);
    expect(place(), (0, 100));
    await next.up();
    editor.view.wheel.stop();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('takes the focus only on the text', (tester) async {
    await show(tester);
    await tester.tapAt(const Offset(1, 30));
    await tester.pump(const Duration(seconds: 1));
    expect(focusNode.hasFocus, isFalse);
    await tester.tapAt(at(2, 6));
    await tester.pump(const Duration(seconds: 1));
    expect(focusNode.hasFocus, isTrue);
    // The focus alone builds nothing anew.
    final rebuilt = <Widget>[];
    debugOnRebuildDirtyWidget = (element, _) => rebuilt.add(element.widget);
    focusNode.unfocus();
    // The first one only lets the focus go.
    await tester.pump();
    await tester.pump();
    debugOnRebuildDirtyWidget = null;
    expect(rebuilt.whereType<TouchListener>(), isEmpty);
  });

  testWidgets('offers its gestures to no screen reader', (tester) async {
    // They would act in the middle of the editor, wherever the text is.
    final semantics = tester.ensureSemantics();
    await show(tester);
    expect(
      find.semantics.byAnyAction(const [.longPress, .scrollUp, .scrollLeft]),
      findsNothing,
    );
    // The one of the text field only gives it the focus.
    final field = find.semantics.byAction(.tap);
    expect(field.evaluate().single.flagsCollection.isTextField, isTrue);
    final before = editor.viewModel.selection;
    tester.semantics.tap(field);
    await tester.pump();
    expect(editor.viewModel.selection, before);
    semantics.dispose();
  });

  testWidgets('hears programs that help to use the device', (tester) async {
    await show(tester);
    final finger = await tester.startGesture(at(9, 10), kind: .unknown);
    await moveSlowly(finger, const Offset(0, -10), 5);
    expect(place(), (0, 50));
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
  });
}
