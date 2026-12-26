import 'package:donaco/view.dart';

import '../cursor_setup.dart';
import '../scenario.dart';

/// Covers `scrollbarState.ts`, and what `scrollableElement.ts` makes of the
/// wheel: where the slider is, where a click and a turn scroll to, and whether
/// it was a wheel that turned.
class ScrollbarScenario extends Scenario {
  const ScrollbarScenario();

  @override
  String get name => 'scrollbar';

  @override
  Object? generate(Rng rng) {
    // Without room for the slider upstream moves it the wrong way or divides by
    // zero; there the port has its own tests.
    final arrow = rng.below(3) == 0 ? rng.below(20) : 0;
    final opposite = rng.below(2) == 0 ? rng.below(20) : 0;
    final visible = 2 * arrow + opposite + 21 + rng.below(1500);
    final all = switch (rng.below(4)) {
      0 => rng.below(2 * visible),
      1 => visible + rng.below(5),
      _ => visible + rng.below(1 << 26),
    };
    List<int> side() {
      final size = rng.below(900);
      final scrollSize = size + rng.below(rng.below(2) == 0 ? 200 : 20000);
      return [size, scrollSize, rng.below(scrollSize - size + 1)];
    }

    // A wheel turns in whole notches, a trackpad in parts of them.
    final parts = const [1, 1, 2, 40, 120][rng.below(5)];
    num delta() => (rng.below(9) - 4) * (1 + rng.below(3)) / parts;
    return {
      'state': [
        arrow,
        opposite,
        visible,
        all,
        rng.below(all > visible ? all - visible + 1 : 1),
      ],
      'places': [for (var i = 0; i < 4; i++) rng.below(visible)],
      'turns': [
        for (var i = 1 + rng.below(9); i > 0; i--)
          () {
            // With Shift only up and down: macOS turns that to the side itself.
            final shift = rng.below(6) == 0;
            return [
              if (!shift && rng.below(3) == 0) delta() else 0,
              if (rng.below(6) > 0) delta() else 0,
              shift,
              rng.below(6) == 0,
            ];
          }(),
      ],
      'view': [...side(), ...side()],
      'sensitivity': const [1, 1, 2, 0.5, -1, 0.3, 1.5, 1.1, 0.7][rng.below(9)],
      'fastSensitivity': const [5, 5, 0.5, 2.5, 1.1][rng.below(5)],
      'predominantAxis': rng.below(3) > 0,
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    return [_slider(input), _wheel(input)];
  }

  static Object? _slider(Map<String, Object?> input) {
    final [arrow, opposite, visible, all, position] = (input['state']! as List)
        .cast<int>();
    final state = ScrollbarState(
      arrowSize: arrow,
      oppositeScrollbarSize: opposite,
      visibleSize: visible,
      scrollSize: all,
      scrollPosition: position,
    );
    return [
      state.size,
      state.isNeeded,
      state.sliderSize,
      state.sliderPosition,
      [
        for (final place in (input['places']! as List).cast<int>())
          [
            state.scrollPositionFromOffset(place.toDouble()),
            state.scrollPositionFromOffsetPaged(place.toDouble()),
            state.scrollPositionFromDelta(place.toDouble()),
          ],
      ],
    ];
  }

  static Object? _wheel(Map<String, Object?> input) {
    final [width, scrollWidth, scrollLeft, height, scrollHeight, scrollTop] = [
      for (final value in input['view']! as List) (value as num).toDouble(),
    ];
    final options = computeOptions({
      'mouseWheelScrollSensitivity': input['sensitivity'],
      'fastScrollSensitivity': input['fastSensitivity'],
      'scrollPredominantAxis': input['predominantAxis'],
    });
    var state = ScrollState(
      forceIntegerValues: true,
      width: width,
      scrollWidth: scrollWidth,
      scrollLeft: scrollLeft,
      height: height,
      scrollHeight: scrollHeight,
      scrollTop: scrollTop,
    );
    final classifier = MouseWheelClassifier();
    return [
      for (final turn in (input['turns']! as List).cast<List<Object?>>())
        if (turn case [
          final num x,
          final num y,
          final bool shift,
          final bool alt,
        ])
          () {
            classifier.accept(x.toDouble(), y.toDouble());
            final target = computeWheelScroll(
              x.toDouble(),
              y.toDouble(),
              state: state,
              options: options,
              turnsSideways: shift,
              isFast: alt,
            );
            if (target != null) {
              state = state.withScrollPosition(
                scrollLeft: target.scrollLeft,
                scrollTop: target.scrollTop,
              );
            }
            return [
              classifier.isPhysicalMouseWheel,
              state.scrollLeft,
              state.scrollTop,
            ];
          }(),
    ];
  }
}
