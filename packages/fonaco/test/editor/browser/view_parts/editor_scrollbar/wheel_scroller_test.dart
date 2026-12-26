@TestOn('vm')
library;

import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart' show FrictionSimulation;
import 'package:flutter/widgets.dart' show ClampingScrollSimulation;
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/editor_scrollbar/wheel_scroller.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  tearDown(() => editor.dispose());

  WheelScroller create([EditorOptions? options, int lineCount = 1000]) {
    editor = TestEditor(
      List.filled(lineCount, 'x' * 100).join('\n'),
      options: options,
    );
    editor.view.render();
    return editor.view.wheel;
  }

  (int, int) place() =>
      (editor.layout.currentScrollLeft, editor.layout.currentScrollTop);

  group('WheelScroller', () {
    test('scrolls by 50 pixels for each notch', () {
      final wheel = create()..turnWheel(const Offset(0, 40));
      expect(place(), (0, 50));
      wheel.turnWheel(const Offset(0, 200), pixelsPerNotch: 100);
      expect(place(), (0, 150));
      wheel.turnWheel(const Offset(0, 40), turnsSideways: true);
      expect(place(), (50, 150));
      wheel.turnWheel(const Offset(0, -40), isFast: true);
      expect(place(), (50, 0));
    });

    test('goes in steps if the user wants that', () {
      final wheel = create(EditorOptions(smoothScrolling: true))
        ..turnWheel(const Offset(0, 40))
        ..turnWheel(const Offset(0, 40));
      expect(place(), (0, 0));
      // Both turns count, although the first has not begun.
      expect(editor.layout.futureViewport.top, 100);
      // A trackpad moves the text at once.
      wheel.moveBy(const Offset(0, 40));
      expect(place(), (0, 150));
      expect(editor.layout.hasPendingScrollAnimation, isFalse);
    });

    test('moves the text with the fingers', () {
      create()
        ..moveBy(const Offset(4, 8))
        ..moveBy(const Offset(9, 8))
        ..moveBy(const Offset(0, 0.1));
      expect(place(), (12, 11));
    });

    test('takes what scrolls, or all', () {
      final wheel = create();
      bool accepts(Offset pixels, {bool turnsSideways = false}) =>
          wheel.accepts(pixels, turnsSideways: turnsSideways, isFast: false);

      expect(accepts(const Offset(0, -1)), isTrue);
      editor.configuration.updateOptions(
        EditorOptions(
          scrollbar: const EditorScrollbarOptions(
            alwaysConsumeMouseWheel: false,
          ),
        ),
      );
      expect(accepts(const Offset(0, -1)), isFalse);
      expect(accepts(const Offset(0, 1)), isTrue);
      expect(accepts(const Offset(0, -1), turnsSideways: true), isFalse);
      wheel.moveBy(const Offset(9, 0));
      expect(accepts(const Offset(0, -1), turnsSideways: true), isTrue);
      editor.configuration.updateOptions(
        EditorOptions(
          scrollbar: const EditorScrollbarOptions(handleMouseWheel: false),
        ),
      );
      expect(accepts(const Offset(0, 1)), isFalse);
    });

    test('goes on without the fingers and becomes slower', () {
      create().release(const Offset(0, 1000));
      expect(place(), (0, 0));
      final steps = <int>[];
      while (editor.view.wheel.isGoingOn) {
        final (_, before) = place();
        editor.nextFrame();
        steps.add(place().$2 - before);
        expect(steps.length, lessThan(200));
      }
      // 1000 pixels per second are 20 for the first frame, by 1.25.
      expect(steps.first, 20);
      expect(steps.last, lessThanOrEqualTo(2));
      for (final (i, step) in steps.skip(1).indexed) {
        expect(step, lessThanOrEqualTo(steps[i] + 1));
      }
      expect(steps.length * 16, inInclusiveRange(300, 700));
    });

    test('keeps the text under a finger, also in parts of a pixel', () {
      final wheel = create();
      for (var i = 0; i < 10; i++) {
        wheel.dragBy(const Offset(-0.5, -2.25));
      }
      expect(place(), (5, 22));
      wheel.dragBy(const Offset(0, -0.5));
      expect(place(), (5, 23));
      // Past the start nothing is kept: the text turns back with the finger.
      wheel
        ..dragBy(const Offset(100, 100))
        ..dragBy(const Offset(-3, -3));
      expect(place(), (3, 3));
    });

    test('turns back at once with a finger that went a pixel past the end', () {
      final wheel = create(EditorOptions(scrollBeyondLastLine: false), 100)
        ..dragBy(const Offset(0, -100000));
      final (_, end) = place();
      for (final past in [1.0, 1.5]) {
        wheel
          ..dragBy(Offset(0, -past))
          ..dragBy(const Offset(0, 1));
        expect(place(), (0, end - 1));
        wheel.dragBy(const Offset(0, -1));
      }
    });

    test('does not remember how far a finger went past the end', () {
      final wheel = create(EditorOptions(scrollBeyondLastLine: false), 2);
      wheel.dragBy(const Offset(0, -100));
      expect(place(), (0, 0));
      editor.model.applyEdits([
        SingleEditOperation(range: const Range(1, 1, 1, 1), text: '\n' * 100),
      ]);
      expect(place(), (0, 0));
    });

    test('goes on after a finger as other lists of the system', () {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      create();
      int distance(TargetPlatform platform, double speed) {
        debugDefaultTargetPlatformOverride = platform;
        editor.layout.setScrollPosition(.immediate, scrollTop: 0);
        final wheel = editor.view.wheel..releaseDrag(Offset(0, -speed));
        for (var i = 0; wheel.isGoingOn; i++) {
          expect(i, lessThan(1000));
          editor.nextFrame();
        }
        return place().$2;
      }

      final simulation = ClampingScrollSimulation(position: 0, velocity: 1000);
      expect(distance(.android, 1000), closeTo(simulation.x(10), 2));
      // Also where two fingers on a trackpad would need the option.
      expect(distance(.linux, 1000), closeTo(simulation.x(10), 2));
      expect(
        distance(.iOS, 1000),
        closeTo(FrictionSimulation(0.135, 0, 1000).finalX, 6),
      );
      expect(distance(.android, 49), 0);
    });

    test('ends after a finger when nobody sees it move any more', () {
      debugDefaultTargetPlatformOverride = .iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final wheel = create()..releaseDrag(const Offset(0, -1000));
      final start = editor.now;
      var last = start;
      while (wheel.isGoingOn) {
        final before = place();
        editor.nextFrame();
        if (place() != before) {
          last = editor.now;
        }
      }
      expect(editor.now - last, lessThan(150));
      // A list of Flutter ends at 10 pixels per second on a screen with two pixels
      // for each logical one: after 2.3 seconds.
      // The first picture after that comes with 2304.
      expect(editor.now - start, 2304);
    });

    test('forgets the part of a pixel when a trackpad goes on', () {
      final wheel = create()..dragBy(const Offset(0, -10.9));
      expect(place(), (0, 10));
      wheel.moveBy(const Offset(0, 8));
      expect(place(), (0, 20));
      wheel.dragBy(const Offset(0, -0.5));
      expect(place(), (0, 20));
    });

    test('does not go on after a slow movement', () {
      final wheel = create()..release(const Offset(0, 49.9));
      expect(wheel.isGoingOn, isFalse);
      wheel.release(const Offset(0, 50));
      expect(wheel.isGoingOn, isTrue);
      wheel.releaseDrag(const Offset(0, -49.9));
      expect(wheel.isGoingOn, isFalse);
      wheel.releaseDrag(const Offset(0, -50));
      expect(wheel.isGoingOn, isTrue);
    });

    test('ends at the end of the text, whatever part of a pixel is left', () {
      final wheel = create(EditorOptions(scrollBeyondLastLine: false), 100)
        ..dragBy(const Offset(-0.5, -100000))
        ..releaseDrag(const Offset(0, -3000));
      editor.nextFrame();
      expect(wheel.isGoingOn, isFalse);
    });

    test('does not go on before the view is shown', () {
      editor = TestEditor('x\n' * 1000, isShown: false);
      editor.view.wheel.releaseDrag(const Offset(0, -1000));
      expect(editor.view.wheel.isGoingOn, isFalse);
    });

    for (final (platform, simulation) in [
      (TargetPlatform.iOS, FrictionSimulation(0.135, 0, 1000)),
      (
        TargetPlatform.android,
        ClampingScrollSimulation(position: 0, velocity: 1000),
      ),
    ]) {
      test('begins on ${platform.name} where the finger has left', () {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        create().releaseDrag(const Offset(0, -1000));
        editor.nextFrame();
        expect(place(), (0, simulation.x(0.016).floor()));
      });
    }

    test('goes on on Linux only if the user wants it', () {
      debugDefaultTargetPlatformOverride = .linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final wheel = create()..release(const Offset(0, 1000));
      expect(wheel.isGoingOn, isFalse);
      editor.configuration.updateOptions(EditorOptions(inertialScroll: true));
      wheel.release(const Offset(0, 1000));
      expect(wheel.isGoingOn, isTrue);
    });

    test('is where the lists of Flutter are, some time after the start', () {
      final wheel = create(null, 10000);
      editor.now = 123456;
      wheel.release(const Offset(0, 200000));
      // A second picture at the same time does not end it.
      editor.nextFrame(0);
      expect(wheel.isGoingOn, isTrue);
      editor.nextFrame(2000);
      // 0.135 of the speed is left after each second, and a brake takes 1400
      // pixels per second from it in each.
      const drag = 0.135;
      final distance =
          200000 * (drag * drag - 1) / math.log(drag) - 1400 / 2 * 2 * 2;
      expect(place().$2, (distance * 1.25).ceil());
    });

    test('stops at the end, and when something else scrolls', () {
      final wheel = create()..release(const Offset(0, -1000));
      editor.nextFrame();
      expect(editor.view.wheel.isGoingOn, isFalse);

      wheel.release(const Offset(0, 1000));
      editor.nextFrame();
      expect(editor.view.wheel.isGoingOn, isTrue);
      editor.layout.setScrollPosition(.immediate, scrollTop: 500);
      editor.nextFrame();
      expect(place(), (0, 500));
      expect(editor.view.wheel.isGoingOn, isFalse);

      for (final stop in [
        wheel.stop,
        () => wheel.turnWheel(const Offset(0, 40)),
        () => wheel.moveBy(const Offset(0, 40)),
        wheel.dispose,
      ]) {
        wheel.release(const Offset(0, 1000));
        editor.nextFrame();
        stop();
        expect(editor.view.wheel.isGoingOn, isFalse);
      }
    });

    test('goes on although the text becomes wider', () {
      create().release(const Offset(0, 1000));
      editor.nextFrame();
      editor.layout.maxLineWidth = 5000;
      editor.nextFrame();
      expect(editor.view.wheel.isGoingOn, isTrue);
    });
  });
}
