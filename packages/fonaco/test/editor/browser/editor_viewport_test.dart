@TestOn('vm')
library;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/line_text.dart';

import '../../support/test_editor.dart';
import '../../support/test_font.dart';

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;

  /// Shows an editor of 400 by 240 pixels in the middle of the window.
  Future<void> show(
    WidgetTester tester, {
    EditorOptions? options,
    PartStyle? Function(String className)? styleOfDecoration,
    Widget Function(Widget editor)? around,
  }) async {
    editor = TestEditor(
      List.filled(1000, 'x' * 100).join('\n'),
      options: options,
      styleOfDecoration: styleOfDecoration,
    );
    addTearDown(editor.dispose);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    final viewport = SizedBox(
      width: 400,
      height: 240,
      child: EditorViewport(
        view: editor.view,
        configuration: editor.configuration,
      ),
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: Center(child: around?.call(viewport) ?? viewport),
      ),
    );
  }

  final viewport = find.byType(EditorViewport);
  int top() => editor.layout.currentScrollTop;

  /// How often each layer was painted.
  List<int> countPaints() {
    final counts = [0, 0];
    for (final (i, layer) in [
      editor.view.textLayer,
      editor.view.scrollLayer,
    ].indexed) {
      layer.addListener(() => counts[i]++);
    }
    return counts;
  }

  group('EditorViewport', () {
    testWidgets('gives the editor its room and paints it at once', (
      tester,
    ) async {
      await show(tester);
      final EditorEnvironment(:width, :height, :pixelRatio) =
          editor.configuration.environment;
      expect((width, height), (400, 240));
      expect(pixelRatio, tester.view.devicePixelRatio);
      expect(editor.view.getLineWidth(1), 1200);
      expect(tester.binding.hasScheduledFrame, isFalse);

      await tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: EditorViewport(
            view: editor.view,
            configuration: editor.configuration,
          ),
        ),
      );
      final layout = editor.configuration.options.get(.layoutInfo);
      expect((layout.width, layout.height), (800, 600));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('paints only what has changed', (tester) async {
      await show(tester);
      final counts = countPaints();
      await tester.pump();
      expect(counts, [0, 0]);

      editor.layout.setScrollPosition(.immediate, scrollTop: 100);
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      expect(counts, [1, 1]);
      expect(editor.view.getLineWidth(14), 1200);

      editor.model.applyEdits([
        const SingleEditOperation(range: Range(5, 1, 5, 2), text: 'y'),
      ]);
      await tester.pump();
      expect(counts, [2, 1]);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('scrolls with the wheel', (tester) async {
      await show(tester);
      final pointer = TestPointer(1, .mouse)..hover(tester.getCenter(viewport));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
      // Flutter tells of 100 pixels for a notch on Android, which the tests are.
      expect(top(), 50);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      expect(top(), 300);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect((top(), editor.layout.currentScrollLeft), (300, 50));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('scrolls as far for a notch on each system', (tester) async {
      await show(tester);
      final pointer = TestPointer(1, .mouse)..hover(tester.getCenter(viewport));
      for (final (i, system) in TargetPlatform.values.indexed) {
        debugDefaultTargetPlatformOverride = system;
        // What the engine of Flutter tells of one.
        final notch = switch (system) {
          .macOS || .iOS => 40.0,
          .linux => 53.0,
          // Of the screen, which has another scale here.
          .windows => 100.0 / tester.view.devicePixelRatio,
          .android || .fuchsia => 100.0,
        };
        await tester.sendEventToBinding(pointer.scroll(Offset(0, 4 * notch)));
        debugDefaultTargetPlatformOverride = null;
        expect(top(), 200 * (i + 1), reason: '$system');
      }
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets(
      'leaves what is around it alone, if the user does not want it',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await show(
          tester,
          around: (editor) => SingleChildScrollView(
            controller: controller,
            child: SizedBox(height: 2000, child: Center(child: editor)),
          ),
        );
        controller.jumpTo(700);
        await tester.pump();
        final pointer = TestPointer(1, .mouse)
          ..hover(tester.getCenter(viewport));
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
        expect(controller.offset, 700);
        editor.configuration.updateOptions(
          EditorOptions(
            scrollbar: const EditorScrollbarOptions(
              alwaysConsumeMouseWheel: false,
            ),
          ),
        );
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
        expect(controller.offset, 600);
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
        expect((top(), controller.offset), (50, 600));
        await tester.pump(const Duration(seconds: 2));
      },
    );

    testWidgets('follows two fingers on a trackpad, and goes on after them', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await show(
        tester,
        around: (editor) => SingleChildScrollView(
          controller: controller,
          child: SizedBox(height: 2000, child: Center(child: editor)),
        ),
      );
      controller.jumpTo(700);
      await tester.pump();
      final center = tester.getCenter(viewport);
      final gesture = await tester.createGesture(kind: .trackpad);
      await gesture.panZoomStart(center);
      for (var i = 1; i <= 10; i++) {
        await gesture.panZoomUpdate(
          center,
          pan: Offset(0, -8.0 * i),
          timeStamp: Duration(milliseconds: 16 * i),
        );
      }
      expect(top(), 100);
      await gesture.panZoomEnd(timeStamp: const Duration(milliseconds: 170));
      expect(editor.view.wheel.isGoingOn, isTrue);
      editor.nextFrame();
      expect(top(), greaterThan(105));
      expect(controller.offset, 700);

      // A finger on the trackpad holds the text.
      await gesture.panZoomStart(
        center,
        timeStamp: const Duration(milliseconds: 200),
      );
      expect(editor.view.wheel.isGoingOn, isFalse);
      await gesture.panZoomEnd(timeStamp: const Duration(milliseconds: 210));
      expect(editor.view.wheel.isGoingOn, isFalse);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('turns the movement of two fingers to the side with shift, except on macOS, '
        'and takes the speed as the system does', (tester) async {
      await show(tester, options: EditorOptions(inertialScroll: true));
      final center = tester.getCenter(viewport);
      final isMac = defaultTargetPlatform == .macOS;
      final expected = isMac
          ? MacOSScrollViewFlingVelocityTracker(.trackpad)
          : VelocityTracker.withKind(.trackpad);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      final gesture = await tester.createGesture(kind: .trackpad);
      await gesture.panZoomStart(center);
      // Faster and faster, which the two ways to compute the speed see
      // differently.
      var pan = Offset.zero;
      for (var i = 1; i <= 8; i++) {
        pan += Offset(0, -4.0 * i);
        final time = Duration(milliseconds: 16 * i);
        expected.addPosition(time, pan);
        await gesture.panZoomUpdate(center, pan: pan, timeStamp: time);
      }
      int moved() => isMac ? top() : editor.layout.currentScrollLeft;
      expect((
        top(),
        editor.layout.currentScrollLeft,
      ), isMac ? (180, 0) : (0, 180));

      await gesture.panZoomEnd(timeStamp: const Duration(milliseconds: 129));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      editor.nextFrame(100);
      final speed = expected.getVelocity().pixelsPerSecond.distance;
      final distance = FrictionSimulation(
        0.135,
        0,
        speed,
        constantDeceleration: 1400,
      ).x(0.1);
      expect(moved(), closeTo(180 + 1.25 * distance, 1));
      await tester.pump(const Duration(seconds: 2));
    }, variant: const TargetPlatformVariant({.macOS, .linux}));

    testWidgets(
      'goes on after the fingers where the system does, or the user wants it',
      (tester) async {
        await show(tester);
        final center = tester.getCenter(viewport);
        Future<bool> goesOn(TargetPlatform system) async {
          debugDefaultTargetPlatformOverride = system;
          final gesture = await tester.createGesture(kind: .trackpad);
          await gesture.panZoomStart(center);
          for (var i = 1; i <= 10; i++) {
            await gesture.panZoomUpdate(
              center,
              pan: Offset(0, -8.0 * i),
              timeStamp: Duration(milliseconds: 16 * i),
            );
          }
          await gesture.panZoomEnd(
            timeStamp: const Duration(milliseconds: 170),
          );
          debugDefaultTargetPlatformOverride = null;
          return editor.view.wheel.isGoingOn;
        }

        expect(await goesOn(.macOS), isTrue);
        expect(await goesOn(.windows), isTrue);
        expect(await goesOn(.linux), isFalse);
        editor.configuration.updateOptions(EditorOptions(inertialScroll: true));
        expect(await goesOn(.linux), isTrue);

        // A click holds the text, and so does a finger on the trackpad, of which
        // the engine tells in its own way.
        final mouse = TestPointer(1, .mouse);
        await tester.sendEventToBinding(mouse.down(center));
        expect(editor.view.wheel.isGoingOn, isFalse);
        await tester.sendEventToBinding(mouse.up());
        expect(await goesOn(.macOS), isTrue);
        await tester.sendEventToBinding(
          (TestPointer(3, .mouse)..hover(center)).scrollInertiaCancel(),
        );
        expect(editor.view.wheel.isGoingOn, isFalse);
        await tester.pump(const Duration(seconds: 2));
      },
    );

    testWidgets('leaves a movement to others that it does not take', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await show(
        tester,
        options: EditorOptions(
          scrollbar: const EditorScrollbarOptions(handleMouseWheel: false),
        ),
        around: (editor) => SingleChildScrollView(
          controller: controller,
          child: SizedBox(height: 2000, child: Center(child: editor)),
        ),
      );
      controller.jumpTo(700);
      await tester.pump();
      final center = tester.getCenter(viewport);
      for (var i = 1; i <= 2; i++) {
        final before = controller.offset;
        final gesture = await tester.createGesture(kind: .trackpad);
        await gesture.panZoomStart(center);
        await gesture.panZoomUpdate(center, pan: const Offset(0, -60));
        await gesture.panZoomUpdate(center, pan: const Offset(0, -90));
        await gesture.panZoomEnd();
        expect(controller.offset, greaterThan(before));
        expect(top(), 0);
        await tester.pumpAndSettle();
      }
    });

    testWidgets('shows another editor in the same place', (tester) async {
      await show(tester);
      final first = editor;
      final second = editor = TestEditor('abc');
      addTearDown(second.dispose);
      Future<void> showSecond() => tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: Center(
            child: SizedBox(
              width: 300,
              height: 200,
              child: EditorViewport(
                view: second.view,
                configuration: second.configuration,
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: Center(
            child: SizedBox(
              width: 300,
              height: 200,
              child: EditorViewport(
                view: first.view,
                configuration: first.configuration,
              ),
            ),
          ),
        ),
      );
      expect(first.configuration.environment.width, 300);
      await showSecond();
      expect(first.view.onNeedsRender, isNull);
      expect(second.view.onNeedsRender, isNotNull);
      final EditorEnvironment(:width, :height) =
          second.configuration.environment;
      expect((width, height), (300, 200));
      expect(second.view.getLineWidth(1), 36);
      await expectLater(
        viewport,
        paints..rect(rect: const .fromLTWH(0, 0, 300, 200)),
      );

      // It is painted again as soon as it changes, and only then.
      final counts = countPaints();
      await showSecond();
      expect(counts, [0, 0]);
      second.model.applyEdits([
        const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'y'),
      ]);
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump(const Duration(seconds: 2));
      expect(counts.first, 1);

      tester.view.devicePixelRatio = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pump();
      expect(second.configuration.environment.pixelRatio, 1.5);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('paints an editor that comes back, although it is the same', (
      tester,
    ) async {
      await show(tester);
      final first = editor;
      final second = TestEditor('abc');
      addTearDown(second.dispose);
      Future<List<int>> showAndRead(TestEditor editor) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: .ltr,
            child: Center(
              child: SizedBox(
                width: 400,
                height: 240,
                child: RepaintBoundary(
                  child: EditorViewport(
                    view: editor.view,
                    configuration: editor.configuration,
                  ),
                ),
              ),
            ),
          ),
        );
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.ancestor(of: viewport, matching: find.byType(RepaintBoundary)),
        );
        final image = boundary.toImageSync();
        final bytes = await tester.runAsync(image.toByteData);
        image.dispose();
        return bytes!.buffer.asUint8List();
      }

      final firstPicture = await showAndRead(first);
      final secondPicture = await showAndRead(second);
      expect(listEquals(firstPicture, secondPicture), isFalse);
      // Nothing has changed in it since then.
      expect(listEquals(await showAndRead(first), firstPicture), isTrue);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('hands the mouse to the scrollbars', (tester) async {
      await show(tester);
      final Rect(:topRight, :center) = tester.getRect(viewport);
      final mouse = await tester.createGesture(kind: .mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      final scrollbar = editor.view.scrollbar;
      const place = Offset(390, 120);
      // They are seen for a moment when a text is opened.
      expect(scrollbar.contains(place), isTrue);
      await tester.pump(const Duration(milliseconds: 500));
      expect(scrollbar.contains(place), isFalse);
      await mouse.moveTo(center);
      expect(scrollbar.contains(place), isTrue);

      await mouse.moveTo(topRight + const Offset(-10, 120));
      await mouse.down(topRight + const Offset(-10, 120));
      final clicked = top();
      expect(clicked, greaterThan(10000));
      await mouse.moveBy(const Offset(200, 20));
      expect(top(), greaterThan(clicked));
      expect(scrollbar.contains(place), isTrue);
      await mouse.up();
      await mouse.moveTo(Offset.zero);
      expect(scrollbar.contains(place), isFalse);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('gives the slider only to the first button', (tester) async {
      await show(tester);
      final Rect(:topRight, :center) = tester.getRect(viewport);
      final place = topRight + const Offset(-10, 120);
      final mouse = TestPointer(1, .mouse);
      await tester.sendEventToBinding(mouse.hover(center));
      await tester.sendEventToBinding(
        mouse.down(place, buttons: kSecondaryButton),
      );
      expect(top(), 0);
      await tester.sendEventToBinding(mouse.up());

      for (final end in <PointerEvent Function(TestPointer pointer)>[
        // Another button too, as in upstream
        (pointer) =>
            pointer.move(place, buttons: kPrimaryButton | kSecondaryButton),
        (pointer) => pointer.cancel(),
        (pointer) => pointer.up(),
      ]) {
        final pointer = TestPointer(2, .mouse);
        final event = pointer.down(place);
        await tester.sendEventToBinding(event);
        final clicked = top();
        expect(clicked, greaterThan(10000));
        await tester.sendEventToBinding(end(pointer));
        // It holds the slider no more, wherever the mouse goes.
        editor.view.scrollbar.onPointerMove(
          const Offset(390, 160),
          pointer: event.pointer,
        );
        expect(top(), clicked);
        if (pointer.isDown) {
          await tester.sendEventToBinding(pointer.up());
        }
      }
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('has the slider under the mouse, not under a finger', (
      tester,
    ) async {
      await show(tester);
      final Rect(:topLeft, :center) = tester.getRect(viewport);
      const place = Offset(390, 120);
      Future<Color> colorAfterDrag(PointerDeviceKind kind) async {
        final pointer = TestPointer(kind == .mouse ? 1 : 2, kind);
        await tester.sendEventToBinding(pointer.down(topLeft + place));
        // To the side, so that the text stays where it is
        await tester.sendEventToBinding(
          pointer.move(topLeft + place - const Offset(1, 0)),
        );
        await tester.sendEventToBinding(pointer.up());
        final picture = await tester.runAsync(() => editor.draw());
        return picture!.colorAt(390, 120);
      }

      await tester.sendEventToBinding(TestPointer(1, .mouse).hover(center));
      editor
        ..nextFrame(200)
        ..nextFrame();
      final touched = await colorAfterDrag(.touch);
      expect(await colorAfterDrag(.mouse), isNot(touched));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('lets go of the mouse when it is gone', (tester) async {
      await show(tester);
      final place = tester.getRect(viewport).topRight + const Offset(-10, 120);
      final mouse = await tester.createGesture(kind: .mouse);
      await mouse.addPointer(location: place);
      await mouse.down(place);
      final clicked = top();
      await tester.pumpWidget(const SizedBox());
      expect(editor.view.isShown, isFalse);
      await mouse.moveBy(const Offset(0, 40));
      await mouse.up();
      expect(top(), clicked);
      await mouse.removePointer();
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('keeps a view that comes from another place', (tester) async {
      await show(tester);
      final a = editor;
      final b = TestEditor('b', isShown: false);
      addTearDown(b.dispose);
      Future<void> place(TestEditor? left, TestEditor? right) =>
          tester.pumpWidget(
            Row(
              textDirection: .ltr,
              children: [
                for (final (i, it) in [left, right].indexed)
                  Expanded(
                    key: ValueKey(i),
                    child: it == null
                        ? const SizedBox()
                        : EditorViewport(
                            view: it.view,
                            configuration: it.configuration,
                          ),
                  ),
              ],
            ),
          );
      (bool, bool) areShown() => (a.view.isShown, b.view.isShown);

      await place(null, a);
      expect(areShown(), (true, false));
      a.view.scrollbar.onMouseOver(const Offset(100, 100));
      a.view.wheel.release(const Offset(0, 1000));
      await place(a, null);
      expect(areShown(), (true, false));
      expect(a.view.wheel.isGoingOn, isFalse);
      await place(a, b);
      expect(areShown(), (true, true));
      await place(b, a);
      expect(areShown(), (true, true));
      await place(null, a);
      expect(areShown(), (true, false));
      // It still hears of what changes.
      a.layout.setScrollPosition(.immediate, scrollTop: 100);
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('knows where a text was painted', (tester) async {
      await show(tester, options: EditorOptions(wordWrap: .off));
      editor.layout.setScrollPosition(
        .immediate,
        scrollTop: 100,
        scrollLeft: 30,
      );
      await tester.pump();
      final left = editor.configuration.options.get(.layoutInfo).contentLeft;
      const range = Range(7, 5, 7, 8);
      final (:size, :transform, :rect) = editor.view.placeOf(range)!;
      expect(size, const Size(400, 240));
      expect(
        MatrixUtils.transformPoint(transform, .zero),
        tester.getTopLeft(viewport),
      );
      expect(rect, Rect.fromLTWH(left + 4 * 12 - 30, 6 * 24 - 100, 36, 24));
      expect(editor.view.placeOf(const Range(900, 1, 900, 2)), isNull);

      // Its place is not known yet, or no more.
      final box = editor.view.box;
      editor.view.box = RenderLimitedBox();
      expect(editor.view.placeOf(range), isNull);
      editor.view.box = box;
      await tester.pumpWidget(const SizedBox());
      expect(editor.view.placeOf(range), isNull);
    });

    testWidgets('can go after its view', (tester) async {
      await show(tester);
      final other = TestEditor('other');
      Widget viewportOf(TestEditor it) =>
          EditorViewport(view: it.view, configuration: it.configuration);
      await tester.pumpWidget(viewportOf(other));
      final next = TestEditor('next');
      addTearDown(next.dispose);
      other.dispose();
      await tester.pumpWidget(viewportOf(next));
      expect(next.view.isShown, isTrue);
      final last = TestEditor('last');
      await tester.pumpWidget(viewportOf(last));
      last.dispose();
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });

    testWidgets('is not shown in a hidden tab or below another page', (
      tester,
    ) async {
      await show(tester);
      final viewport = EditorViewport(
        view: editor.view,
        configuration: editor.configuration,
      );
      Future<void> check(Widget Function({required bool isSeen}) build) async {
        await tester.pumpWidget(build(isSeen: true));
        expect(editor.view.isShown, isTrue);
        editor.view.wheel.release(const Offset(0, 1000));
        await tester.pumpWidget(build(isSeen: false));
        expect(editor.view.isShown, isFalse);
        expect(editor.view.wheel.isGoingOn, isFalse);
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);
        await tester.pumpWidget(build(isSeen: true));
        expect(editor.view.isShown, isTrue);
        await tester.pump(const Duration(seconds: 2));
      }

      await check(
        ({required isSeen}) => Directionality(
          textDirection: .ltr,
          child: IndexedStack(
            index: isSeen ? 0 : 1,
            children: [viewport, const SizedBox()],
          ),
        ),
      );
      // As a page does it for those below it
      await check(
        ({required isSeen}) => TickerMode(enabled: isSeen, child: viewport),
      );
    });

    testWidgets('leaves what is not done to the next picture', (tester) async {
      await show(tester);
      var paints = 0;
      editor.view.scrollLayer.addListener(() {
        if (++paints < 5) {
          editor.layout.setScrollPosition(.immediate, scrollTop: paints * 24);
        }
      });
      editor.layout.setScrollPosition(.immediate, scrollTop: 10);
      await tester.pump();
      expect((paints, editor.view.needsRender), (3, true));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      expect((paints, editor.view.needsRender), (5, false));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('goes on after an error, with the next change', (tester) async {
      final errors = <Object>[];
      final previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
      var fails = true;
      await show(
        tester,
        styleOfDecoration: (_) => fails
            ? throw StateError('A class without a style')
            : const PartStyle(isBold: true),
      );
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(2, 1, 2, 3),
          options: ModelDecorationOptions(
            description: 'test',
            inlineClassName: 'broken',
          ),
        ),
        ModelDeltaDecoration(
          range: const Range(3, 1, 3, 3),
          options: ModelDecorationOptions(
            description: 'test',
            inlineClassName: 'broken too',
          ),
        ),
      ]);
      final counts = countPaints();
      await tester.pump();
      expect(errors, [isStateError]);
      expect(tester.takeException(), isNull);
      // What is ready is painted, and it does not fail again and again.
      expect(counts.first, 1);
      expect(tester.binding.hasScheduledFrame, isFalse);

      void change(String text) => editor.model.applyEdits([
        SingleEditOperation(range: const Range(5, 1, 5, 1), text: text),
      ]);
      change('y');
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      expect(errors, hasLength(2));
      expect(tester.binding.hasScheduledFrame, isFalse);
      // The lines below are as new as ever, and the scrollbars follow.
      expect(editor.view.getLineWidth(2), 0);
      expect(editor.view.getLineWidth(5), closeTo(1212, 0.1));
      final scrolls = counts.last;
      errors.clear();
      editor.layout.setScrollPosition(.immediate, scrollTop: 10);
      await tester.pump();
      expect(counts.last, scrolls + 1);
      expect(errors, hasLength(1));

      fails = false;
      change('y');
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      expect(errors, hasLength(1));
      // Also the line that failed, which has not changed since.
      expect(editor.view.getLineWidth(2), closeTo(1200, 0.1));
      expect(editor.view.getLineWidth(5), closeTo(1224, 0.1));
      await tester.pumpWidget(const SizedBox());
      expect(editor.view.isShown, isFalse);
      expect(editor.view.onNeedsRender, isNull);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('hears of nothing after it is gone', (tester) async {
      await show(tester);
      await tester.pumpWidget(const SizedBox());
      expect(editor.view.onNeedsRender, isNull);
      editor.layout.setScrollPosition(.immediate, scrollTop: 100);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(const Duration(seconds: 2));
    });
  });
}
