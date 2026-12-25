import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:donaco/src/base/common/scrollable.dart';

import '../scenario.dart';

/// Covers `scrollable.ts`: a view that is scrolled, at once and in steps, while
/// its size changes, also from a listener.
class ScrollableScenario extends Scenario {
  const ScrollableScenario();

  @override
  String get name => 'scrollable';

  @override
  Object? generate(Rng rng) {
    final fractions = rng.below(3) == 0;
    num number(int max) =>
        rng.below(max) + (fractions && rng.below(2) == 0 ? 0.75 : 0);
    num? size(int max) => rng.below(3) == 0
        ? null
        : rng.below(12) == 0
        ? -number(20)
        : number(max);
    // Short and long ways, and positions that cannot be reached
    num? position() => switch (rng.below(8)) {
      0 || 1 => null,
      2 => -number(50),
      3 => number(200),
      _ => number(3000),
    };
    // With these the steps are parts of 97 and 127. Then no position between is
    // whole but for the last digit, where cutting it off could go either way.
    int duration() => const [87, 87, 117, 0][rng.below(4)];
    Map<String, Object?> operation(int kinds) => switch (rng.below(kinds)) {
      0 || 1 => {
        'do': 'size',
        'numbers': [size(400), size(3000), size(200), size(3000)],
        'flag': rng.below(2) == 0,
      },
      2 || 3 => {
        'do': 'now',
        'numbers': [position(), position()],
      },
      4 || 5 || 6 || 7 => {
        'do': 'smooth',
        'numbers': [position(), position()],
        'flag': rng.below(2) == 0,
      },
      8 => {'do': 'duration', 'time': duration()},
      9 when rng.below(4) == 0 => {'do': 'dispose'},
      _ => {'do': 'wait', 'time': 1 + rng.below(rng.below(3) == 0 ? 130 : 40)},
    };
    return {
      'whole': rng.below(3) > 0,
      'duration': duration(),
      'operations': [
        {
          'do': 'size',
          'numbers': [number(400), number(3000), number(200), number(3000)],
          'flag': false,
        },
        for (var i = 3 + rng.below(12); i > 0; i--) operation(16),
      ],
      // What the listener does at each event. No picture is drawn meanwhile.
      'reactions': [
        if (rng.below(4) == 0)
          for (var i = 1 + rng.below(6); i > 0; i--)
            rng.below(3) == 0 ? operation(9) : null,
      ],
    };
  }

  /// Without the noise of the last digits, and -0
  static double _round(double value) =>
      (value * 1e6).round().toDouble() / 1e6 + 0;

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    var now = 1000;
    final waiting = <void Function()>[];
    final log = <Object?>[];
    final reactions = (input['reactions']! as List<Object?>).iterator;
    final scrollable = Scrollable(
      forceIntegerValues: input['whole']! as bool,
      smoothScrollDuration: input['duration']! as int,
      now: () => now,
      scheduleAtNextAnimationFrame: (callback) {
        // Not the function itself, which may be waiting twice.
        void entry() => callback();
        waiting.add(entry);
        return toDisposable(() => waiting.remove(entry));
      },
    );

    void run(Map<String, Object?> operation) {
      final numbers = [
        for (final number
            in operation['numbers'] as List<Object?>? ?? const [null, null])
          (number as num?)?.toDouble(),
      ];
      switch (operation['do']) {
        case 'size':
          scrollable.setScrollDimensions(
            width: numbers[0],
            scrollWidth: numbers[1],
            height: numbers[2],
            scrollHeight: numbers[3],
            useRawScrollPositions: operation['flag']! as bool,
          );
        case 'now':
          scrollable.setScrollPositionNow(
            scrollLeft: numbers[0],
            scrollTop: numbers[1],
          );
        case 'smooth':
          scrollable.setScrollPositionSmooth(
            scrollLeft: numbers[0],
            scrollTop: numbers[1],
            reuseAnimation: operation['flag']! as bool,
          );
        case 'duration':
          scrollable.smoothScrollDuration = operation['time']! as int;
        case 'dispose':
          scrollable.dispose();
        case 'wait':
          now += operation['time']! as int;
          final callbacks = waiting.toList();
          waiting.clear();
          for (final callback in callbacks) {
            callback();
          }
      }
      final ScrollState(
        :rawScrollLeft,
        :rawScrollTop,
        :scrollLeft,
        :scrollTop,
      ) = scrollable.state;
      final future = scrollable.futureState;
      final valid = scrollable.validateScrollPosition(scrollLeft: numbers[0]);
      log.add([
        for (final number in [
          rawScrollLeft,
          rawScrollTop,
          scrollLeft,
          scrollTop,
          future.scrollLeft,
          future.scrollTop,
          valid.scrollLeft,
          valid.scrollTop,
        ])
          _round(number),
        scrollable.hasPendingScrollAnimation,
        waiting.length,
      ]);
    }

    scrollable.onScroll.listen((event) {
      log.add([
        for (final ScrollState(
              :width,
              :scrollWidth,
              :scrollLeft,
              :height,
              :scrollHeight,
              :scrollTop,
            )
            in [event.oldState, event.state])
          for (final number in [
            width,
            scrollWidth,
            scrollLeft,
            height,
            scrollHeight,
            scrollTop,
          ])
            _round(number),
        event.inSmoothScrolling,
        event.widthChanged,
        event.scrollWidthChanged,
        event.scrollLeftChanged,
        event.heightChanged,
        event.scrollHeightChanged,
        event.scrollTopChanged,
      ]);
      if (reactions.moveNext()) {
        if (reactions.current case final Map<String, Object?> reaction) {
          run(reaction);
        }
      }
    });
    for (final operation in input['operations']! as List<Object?>) {
      run(operation! as Map<String, Object?>);
    }
    scrollable.dispose();
    return log;
  }
}
