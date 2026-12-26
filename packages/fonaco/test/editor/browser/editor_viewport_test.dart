@TestOn('vm')
library;

import 'package:donaco/donaco.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';

import '../../support/test_editor.dart';
import '../../support/test_font.dart';

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;

  /// Shows an editor of 400 by 240 pixels in the middle of the window.
  Future<void> show(
    WidgetTester tester, {
    EditorOptions? options,
    Widget Function(Widget editor)? around,
  }) async {
    editor = TestEditor(
      List.filled(1000, 'x' * 100).join('\n'),
      options: options,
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
      expect(counts, [0, 1]);

      editor.changeTheme(.light);
      await tester.pump();
      expect(counts, [1, 2]);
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
          .windows || .android || .fuchsia => 100.0,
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
      await show(tester);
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
      await expectLater(
        viewport,
        paints..rect(rect: const .fromLTWH(0, 0, 300, 200)),
      );

      // It is painted again as soon as it changes, and only then.
      final counts = countPaints();
      await showSecond();
      expect(counts, [0, 0]);
      second.changeTheme(.light);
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
      second.changeTheme(.light);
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
