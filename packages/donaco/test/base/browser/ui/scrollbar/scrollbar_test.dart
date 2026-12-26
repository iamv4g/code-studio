import 'package:donaco/donaco.dart';
import 'package:donaco/src/base/browser/ui/scrollbar/mouse_wheel.dart';
import 'package:donaco/src/base/browser/ui/scrollbar/scrollbar_state.dart';
import 'package:donaco/src/base/browser/ui/scrollbar/scrollbar_visibility.dart';
import 'package:donaco/src/base/common/scrollable.dart';
import 'package:test/test.dart';

import '../../../../editor/test/browser/config/test_configuration.dart';

ScrollbarState _state({
  int arrowSize = 0,
  int oppositeScrollbarSize = 0,
  int visibleSize = 100,
  int scrollSize = 400,
  int scrollPosition = 0,
}) => ScrollbarState(
  arrowSize: arrowSize,
  oppositeScrollbarSize: oppositeScrollbarSize,
  visibleSize: visibleSize,
  scrollSize: scrollSize,
  scrollPosition: scrollPosition,
);

void main() {
  group('the slider', () {
    test('has no room when the other scrollbar or the arrows take it', () {
      final hidden = _state(visibleSize: 10, oppositeScrollbarSize: 14);
      expect((hidden.size, hidden.sliderPosition), (0, 0));
      expect(_state(arrowSize: 60, scrollSize: 100).sliderSize, 0);
      expect(_state(visibleSize: 0, scrollSize: 0).isNeeded, isFalse);
    });

    test('is as long as the part of the text in view', () {
      final state = _state(scrollPosition: 200);
      expect(
        (state.size, state.sliderSize, state.sliderPosition),
        (100, 25, 50),
      );
    });

    test('has the room between the arrows and before the other scrollbar', () {
      final state = _state(
        arrowSize: 10,
        oppositeScrollbarSize: 20,
        scrollSize: 200,
        scrollPosition: 100,
      );
      expect(
        (state.size, state.sliderSize, state.sliderPosition),
        (80, 30, 30),
      );
      expect(
        [
          for (final offset in [39.0, 40.0, 70.0, 71.0])
            state.isOnSlider(offset),
        ],
        [false, true, true, false],
      );
    });

    test('is not needed if all is seen', () {
      for (final scrollSize in [0, 99, 100]) {
        final state = _state(arrowSize: 10, scrollSize: scrollSize);
        expect(state.isNeeded, isFalse);
        expect((state.sliderSize, state.sliderPosition), (80, 0));
        expect(state.scrollPositionFromOffset(50), 0);
        expect(state.scrollPositionFromOffsetPaged(50), 0);
        expect(state.scrollPositionFromDelta(50), 0);
      }
      expect(_state(visibleSize: 0, scrollSize: 0).isNeeded, isFalse);
      expect(_state(scrollSize: 101).isNeeded, isTrue);
    });

    test('goes where the mouse is', () {
      final state = _state(arrowSize: 10, scrollPosition: 100);
      // 80 pixels for a slider of 20: a pixel is 5 of the text.
      expect((state.sliderSize, state.sliderPosition), (20, 20));
      expect(state.scrollPositionFromOffset(50), 150);
      expect(state.scrollPositionFromDelta(10), 150);
      expect(state.scrollPositionFromDelta(-10), 50);
    });

    test('goes to the page before or after it', () {
      final state = _state(arrowSize: 10, scrollPosition: 100);
      expect(state.scrollPositionFromOffsetPaged(29), 0);
      expect(state.scrollPositionFromOffsetPaged(30), 200);
    });

    test('stays where it is without room to move', () {
      for (final visibleSize in [0, 10, 20]) {
        final state = _state(visibleSize: visibleSize, scrollPosition: 70);
        expect(state.sliderSize, 20);
        expect(state.sliderPosition, 0);
        expect(state.scrollPositionFromOffset(3), 70);
        expect(state.scrollPositionFromDelta(3), 70);
      }
    });

    test('is equal by its content', () {
      final states = [
        _state(),
        _state(arrowSize: 1),
        _state(oppositeScrollbarSize: 1),
        _state(visibleSize: 101),
        _state(scrollSize: 401),
        _state(scrollPosition: 1),
      ];
      for (final (i, state) in states.indexed) {
        expect(states.indexOf(state), i);
      }
      expect(_state(), _state());
      expect(_state().hashCode, _state().hashCode);
    });
  });

  group('a scrollbar', () {
    test('comes and goes slowly', () {
      final scrollbar = ScrollbarVisibilityController(.auto)
        ..update(0, isNeeded: true);
      expect(scrollbar.isVisible, isFalse);
      expect(scrollbar.isFadingAt(0), isFalse);

      scrollbar.update(1000, isWanted: true);
      expect(scrollbar.isVisible, isTrue);
      expect(
        [
          for (final now in [1000, 1025, 1100, 1200]) scrollbar.opacityAt(now),
        ],
        [0, 0.25, 1, 1],
      );
      expect(scrollbar.isFadingAt(1099), isTrue);
      expect(scrollbar.isFadingAt(1100), isFalse);

      scrollbar.update(2000, isWanted: false);
      expect(scrollbar.isVisible, isFalse);
      expect(
        [
          for (final now in [2000, 2200, 2800]) scrollbar.opacityAt(now),
        ],
        [1, 0.75, 0],
      );
      expect(scrollbar.isFadingAt(2799), isTrue);
      expect(scrollbar.isFadingAt(2800), isFalse);
    });

    test('comes back from where it is', () {
      final scrollbar = ScrollbarVisibilityController(.auto)
        ..update(0, isNeeded: true, isWanted: true)
        ..update(100, isWanted: false)
        ..update(500, isWanted: true)
        // This changes nothing.
        ..update(525, isWanted: true);
      expect(scrollbar.opacityAt(500), 0.5);
      // Half of the way takes half of the time, as in a browser.
      expect(scrollbar.opacityAt(525), 0.75);
      expect(scrollbar.isFadingAt(549), isTrue);
      expect(scrollbar.isFadingAt(550), isFalse);

      scrollbar
        ..update(1000, isWanted: false)
        ..update(1200, isWanted: true)
        ..update(1210, isWanted: false);
      expect(scrollbar.opacityAt(1210), closeTo(0.85, 1e-9));
      expect(scrollbar.opacityAt(1290), closeTo(0.75, 1e-9));
    });

    test('goes at once if it is not needed', () {
      final scrollbar = ScrollbarVisibilityController(.auto)
        ..update(0, isWanted: true);
      expect(scrollbar.isVisible, isFalse);
      scrollbar
        ..update(0, isNeeded: true)
        ..update(200, isNeeded: false);
      expect(scrollbar.isVisible, isFalse);
      expect(scrollbar.opacityAt(200), 0);
      expect(scrollbar.isFadingAt(200), isFalse);

      // One that goes already goes on.
      scrollbar
        ..update(1000, isNeeded: true)
        ..update(1200, isWanted: false)
        ..update(1300, isNeeded: false);
      expect(scrollbar.opacityAt(1300), 0.875);
      expect(scrollbar.opacityAt(2000), 0);
    });

    test('is always or never there if the user says so', () {
      final scrollbar = ScrollbarVisibilityController(.visible)
        ..update(0, isWanted: false);
      expect(scrollbar.isVisible, isFalse);
      scrollbar.update(0, isNeeded: true);
      expect(scrollbar.isVisible, isTrue);
      scrollbar.update(200, visibility: .hidden, isWanted: true);
      expect(scrollbar.isVisible, isFalse);
      scrollbar.update(1200, visibility: .auto);
      expect(scrollbar.isVisible, isTrue);
    });
  });

  group('the wheel', () {
    test('is not one before its first turn', () {
      expect(MouseWheelClassifier().isPhysicalMouseWheel, isFalse);
    });

    test('turns by whole notches, up to a hundredth', () {
      bool isWheel(double deltaY) =>
          (MouseWheelClassifier()..accept(0, deltaY)).isPhysicalMouseWheel;
      expect(isWheel(1), isTrue);
      expect(isWheel(1.01), isTrue);
      expect(isWheel(0.99), isTrue);
      expect(isWheel(1.0101), isFalse);
      // The first number that is too far away.
      expect(isWheel(0.01 + 2.220446049250313e-14), isFalse);
    });

    ({double? scrollLeft, double? scrollTop})? scroll(
      double deltaX,
      double deltaY, {
      EditorOptions? options,
      bool turnsSideways = false,
      bool isFast = false,
      double scrollLeft = 1000,
      double scrollTop = 1000,
    }) {
      final configuration = TestConfiguration(options ?? EditorOptions());
      addTearDown(configuration.dispose);
      return computeWheelScroll(
        deltaX,
        deltaY,
        state: ScrollState(
          forceIntegerValues: true,
          width: 100,
          scrollWidth: 2100,
          scrollLeft: scrollLeft,
          height: 100,
          scrollHeight: 2100,
          scrollTop: scrollTop,
        ),
        options: configuration.options,
        turnsSideways: turnsSideways,
        isFast: isFast,
      );
    }

    test('scrolls by 50 pixels a notch', () {
      expect(scroll(0, 1), (scrollLeft: null, scrollTop: 1050));
      expect(scroll(0, -2), (scrollLeft: null, scrollTop: 900));
      expect(scroll(1, 0), (scrollLeft: 1050, scrollTop: null));
    });

    test('scrolls down and at the usual speed without a key', () {
      final configuration = TestConfiguration(EditorOptions());
      addTearDown(configuration.dispose);
      final state = ScrollState(
        forceIntegerValues: true,
        width: 100,
        scrollWidth: 2100,
        scrollLeft: 0,
        height: 100,
        scrollHeight: 2100,
        scrollTop: 0,
      );
      expect(
        computeWheelScroll(0, 1, state: state, options: configuration.options),
        (scrollLeft: null, scrollTop: 50),
      );
    });

    test('counts up to the pixel as upstream', () {
      EditorOptions sensitivity(double value) =>
          EditorOptions(mouseWheelScrollSensitivity: value);
      expect(scroll(0, 0.2, options: sensitivity(1.5))!.scrollTop, 1016);
      expect(scroll(0, -3, options: sensitivity(1.1))!.scrollTop, 835);
    });

    test('scrolls by a pixel at the least', () {
      expect(scroll(0, 0.001), (scrollLeft: null, scrollTop: 1001));
      expect(scroll(0, -0.001), (scrollLeft: null, scrollTop: 999));
      expect(scroll(0, 0.022), (scrollLeft: null, scrollTop: 1002));
      expect(scroll(0, 0), isNull);
    });

    test('scrolls in the direction of the longer way', () {
      expect(scroll(1, 2), (scrollLeft: null, scrollTop: 1100));
      expect(scroll(-2, 1), (scrollLeft: 900, scrollTop: null));
      expect(scroll(1, -1), (scrollLeft: null, scrollTop: 950));
      expect(
        scroll(1, 2, options: EditorOptions(scrollPredominantAxis: false)),
        (scrollLeft: 1050, scrollTop: 1100),
      );
    });

    test('scrolls sideways', () {
      expect(scroll(0, 1, turnsSideways: true), (
        scrollLeft: 1050,
        scrollTop: null,
      ));
      expect(scroll(2, 1, turnsSideways: true), (
        scrollLeft: 1100,
        scrollTop: null,
      ));
    });

    test('is multiplied', () {
      final options = EditorOptions(
        mouseWheelScrollSensitivity: -2,
        fastScrollSensitivity: 3,
      );
      expect(scroll(0, 1, options: options), (
        scrollLeft: null,
        scrollTop: 900,
      ));
      expect(scroll(0, 1, options: options, isFast: true), (
        scrollLeft: null,
        scrollTop: 700,
      ));
    });

    test('leads nowhere at the end', () {
      expect(scroll(0, 1, scrollTop: 2000), isNull);
      expect(scroll(0, 1, scrollTop: 1990), (
        scrollLeft: null,
        scrollTop: 2000,
      ));
      expect(scroll(-1, 0, scrollLeft: 0), isNull);
    });
  });
}
