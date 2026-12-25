// Upstream: src/vs/base/test/common/scrollable.test.ts
import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:donaco/src/base/common/scrollable.dart';
import 'package:test/test.dart';

import 'utils.dart';

const _kViewportHeight = 800.0;
const _kAnimationDuration = 125;
const _kLineHeight = 20;

/// Scrolls and gives the visible lines after each 25 ms.
List<(int, int)> simulateSmoothScroll(double from, double to) {
  ScrollState state(double scrollTop) => ScrollState(
    forceIntegerValues: false,
    height: _kViewportHeight,
    scrollHeight: 100000,
    scrollTop: scrollTop,
  );
  final operation = SmoothScrollingOperation.start(
    state(from),
    state(to),
    now: 0,
    duration: _kAnimationDuration,
  );
  return [
    for (var now = 0; now <= 125; now += 25)
      if (operation.tick(now).scrollTop case final scrollTop)
        (
          (scrollTop / _kLineHeight).floor(),
          ((scrollTop + _kViewportHeight) / _kLineHeight).ceil(),
        ),
  ];
}

/// Holds what waits for the next picture, and the time.
class _Frames {
  int now = 1000;
  final List<void Function()> _waiting = [];

  int get length => _waiting.length;

  IDisposable schedule(void Function() callback) {
    _waiting.add(callback);
    return toDisposable(() => _waiting.remove(callback));
  }

  void pass(int milliseconds) {
    now += milliseconds;
    final callbacks = _waiting.toList();
    _waiting.clear();
    for (final callback in callbacks) {
      callback();
    }
  }
}

void main() {
  group('SmoothScrollingOperation', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('scroll 25 lines (40 fit)', () {
      expect(simulateSmoothScroll(0, 500), [
        (5, 46),
        (14, 55),
        (20, 61),
        (23, 64),
        (24, 65),
        (25, 65),
      ]);
    });

    test('scroll 75 lines (40 fit)', () {
      expect(simulateSmoothScroll(0, 1500), [
        (15, 56),
        (44, 85),
        (62, 103),
        (71, 112),
        (74, 115),
        (75, 115),
      ]);
    });

    test('scroll 100 lines (40 fit)', () {
      expect(simulateSmoothScroll(0, 2000), [
        (20, 61),
        (59, 100),
        (82, 123),
        (94, 135),
        (99, 140),
        (100, 140),
      ]);
    });

    test('scroll 125 lines (40 fit)', () {
      expect(simulateSmoothScroll(0, 2500), [
        (16, 57),
        (29, 70),
        (107, 148),
        (119, 160),
        (124, 165),
        (125, 165),
      ]);
    });

    test('scroll 500 lines (40 fit)', () {
      expect(simulateSmoothScroll(0, 10000), [
        (16, 57),
        (29, 70),
        (482, 523),
        (494, 535),
        (499, 540),
        (500, 540),
      ]);
    });
  });

  // Not from upstream
  test('ScrollState has no negative zero', () {
    final state = ScrollState(
      forceIntegerValues: true,
      width: -0.5,
      scrollLeft: -0.5,
    );
    for (final value in [state.width, state.scrollLeft, state.rawScrollLeft]) {
      expect('$value', anyOf('0', '0.0'));
    }
  });

  test('ScrollState begins with nothing at the start', () {
    final state = ScrollState(forceIntegerValues: true);
    expect([
      state.width,
      state.scrollWidth,
      state.scrollLeft,
      state.rawScrollLeft,
      state.height,
      state.scrollHeight,
      state.scrollTop,
      state.rawScrollTop,
    ], List.filled(8, 0));
  });

  group('Scrollable', () {
    final store = ensureNoDisposablesAreLeakedInTestSuite();

    late _Frames frames;
    late Scrollable scrollable;
    late List<(double, bool)> events;

    setUp(() {
      frames = _Frames();
      scrollable = store.add(
        Scrollable(
          forceIntegerValues: true,
          smoothScrollDuration: 100,
          scheduleAtNextAnimationFrame: frames.schedule,
          now: () => frames.now,
        ),
      );
      scrollable.setScrollDimensions(
        height: 100,
        scrollHeight: 1000,
        useRawScrollPositions: false,
      );
      events = [];
      store.add(
        scrollable.onScroll.listen((event) {
          events.add((event.state.scrollTop, event.inSmoothScrolling));
        }),
      );
    });

    test('stays within what can be reached', () {
      scrollable.setScrollPositionNow(scrollTop: 5000.7);
      expect(scrollable.state.scrollTop, 900);
      expect(scrollable.state.rawScrollTop, 5000);
      scrollable.setScrollPositionNow(scrollTop: -5);
      expect(scrollable.state.scrollTop, 0);
      expect(events, [(900.0, false), (0.0, false)]);
      // Nothing changes
      scrollable.setScrollPositionNow(scrollTop: -5);
      expect(events, hasLength(2));
    });

    test(
      'a position that is no number is the start, one without a limit the end',
      () {
        for (final (scrollTop, expected) in [
          (double.nan, 0.0),
          (double.infinity, 900.0),
          (3e9, 900.0),
          (-3e9, 0.0),
          (double.negativeInfinity, 0.0),
        ]) {
          scrollable.setScrollPositionNow(scrollTop: 100);
          events.clear();
          scrollable
            ..setScrollPositionNow(scrollTop: scrollTop)
            ..setScrollPositionNow(scrollTop: scrollTop)
            ..setScrollPositionNow(scrollLeft: 0);
          expect(events, [(expected, false)]);
        }
      },
    );

    test('nothing happens after dispose', () {
      scrollable
        ..setScrollPositionSmooth(scrollTop: 200)
        ..dispose();
      expect(scrollable.hasPendingScrollAnimation, isFalse);
      expect(frames.length, 0);
    });

    test('can come back to the position that was asked for', () {
      for (final (useRawScrollPositions, expected) in [
        (true, 1900.0),
        (false, 900.0),
      ]) {
        scrollable
          ..setScrollDimensions(
            scrollHeight: 1000,
            useRawScrollPositions: false,
          )
          ..setScrollPositionNow(scrollTop: 5000)
          ..setScrollDimensions(
            scrollHeight: 2000,
            useRawScrollPositions: useRawScrollPositions,
          );
        expect(scrollable.state.scrollTop, expected);
      }
    });

    test('goes in steps', () {
      scrollable.setScrollPositionSmooth(scrollTop: 200);
      expect(scrollable.hasPendingScrollAnimation, isTrue);
      expect(scrollable.state.scrollTop, 0);
      expect(scrollable.futureState.scrollTop, 200);
      frames.pass(45);
      expect(scrollable.state.scrollTop, 175);
      frames.pass(55);
      expect(events, [(175.0, true), (200.0, true)]);
      expect(scrollable.hasPendingScrollAnimation, isFalse);
      expect(frames.length, 0);
    });

    test('a long way ends its first part after 33 of 100', () {
      scrollable
        ..smoothScrollDuration = 90
        ..setScrollPositionSmooth(scrollTop: 900);
      frames.pass(22);
      expect(scrollable.state.scrollTop, lessThan(100));
      frames.pass(1);
      expect(scrollable.state.scrollTop, 825);
    });

    test('the last step ends steps that its listener begins', () {
      var isFirst = true;
      store.add(
        scrollable.onScroll.listen((_) {
          if (isFirst) {
            isFirst = false;
            scrollable.setScrollPositionSmooth(scrollTop: 400);
          }
        }),
      );
      scrollable.setScrollPositionSmooth(scrollTop: 200);
      frames.pass(100);
      expect(scrollable.state.scrollTop, 200);
      expect(scrollable.hasPendingScrollAnimation, isFalse);
      expect(frames.length, 0);
    });

    test('takes the time of the system in milliseconds', () async {
      // The first would be at its end after 20 ms if it counted microseconds.
      for (final (duration, wait, isAtEnd) in [
        (10000, 20, false),
        (20, 50, true),
      ]) {
        final scrollable =
            store.add(
                Scrollable(
                  forceIntegerValues: true,
                  smoothScrollDuration: duration,
                  scheduleAtNextAnimationFrame: frames.schedule,
                ),
              )
              ..setScrollDimensions(
                height: 100,
                scrollHeight: 1000,
                useRawScrollPositions: false,
              )
              ..setScrollPositionSmooth(scrollTop: 900);
        await Future<void>.delayed(Duration(milliseconds: wait));
        frames.pass(0);
        expect(scrollable.state.scrollTop, isAtEnd ? 900 : lessThan(900));
      }
    });

    test('goes at once without a duration', () {
      scrollable
        ..smoothScrollDuration = 0
        ..setScrollPositionSmooth(scrollTop: 200);
      expect(events, [(200.0, false)]);
      expect(frames.length, 0);
    });

    test('a position that is set stops the steps', () {
      scrollable
        ..setScrollPositionSmooth(scrollTop: 200)
        ..setScrollPositionNow(scrollTop: 300);
      expect(scrollable.hasPendingScrollAnimation, isFalse);
      expect(frames.length, 0);
      expect(scrollable.state.scrollTop, 300);
    });

    test('a listener can stop the steps', () {
      store.add(
        scrollable.onScroll.listen((event) {
          if (event.inSmoothScrolling) {
            scrollable.setScrollPositionNow(scrollTop: 7);
          }
        }),
      );
      scrollable.setScrollPositionSmooth(scrollTop: 200);
      frames.pass(45);
      expect(scrollable.state.scrollTop, 7);
      expect(frames.length, 0);
    });

    test('a listener that begins new steps waits for one picture', () {
      var isFirst = true;
      store.add(
        scrollable.onScroll.listen((event) {
          if (isFirst) {
            isFirst = false;
            scrollable.setScrollPositionSmooth(scrollTop: 400);
          }
        }),
      );
      scrollable.setScrollPositionSmooth(scrollTop: 200);
      frames.pass(45);
      expect(frames.length, 1);
      frames.pass(200);
      expect(scrollable.state.scrollTop, 400);
      expect(scrollable.hasPendingScrollAnimation, isFalse);
      expect(frames.length, 0);
    });

    test('another target begins new steps, or takes over the old ones', () {
      // New steps from 175 on are at 14 of 110 ms after 4:
      // 175 + 225 * (1 - (96 / 110)^3).
      for (final (reuseAnimation, expected) in [
        (true, 400.0),
        (false, 250.0),
        (null, 250.0),
      ]) {
        scrollable
          ..setScrollPositionNow(scrollTop: 0)
          ..setScrollPositionSmooth(scrollTop: 200);
        frames.pass(45);
        if (reuseAnimation == null) {
          scrollable.setScrollPositionSmooth(scrollTop: 400);
        } else {
          scrollable.setScrollPositionSmooth(
            scrollTop: 400,
            reuseAnimation: reuseAnimation,
          );
        }
        expect(frames.length, 1);
        if (reuseAnimation ?? false) {
          frames.pass(55);
        } else {
          frames.pass(4);
        }
        expect(scrollable.state.scrollTop, expected);
        frames.pass(200);
        expect(scrollable.state.scrollTop, 400);
      }
    });

    test('the same target changes nothing', () {
      scrollable.setScrollPositionSmooth(scrollTop: 200);
      frames.now += 50;
      scrollable.setScrollPositionSmooth(scrollTop: 200);
      frames.pass(50);
      expect(scrollable.state.scrollTop, 200);
    });

    test('the steps follow the size', () {
      scrollable
        ..setScrollPositionSmooth(scrollTop: 800)
        ..setScrollDimensions(scrollHeight: 500, useRawScrollPositions: false);
      expect(scrollable.futureState.scrollTop, 400);
      frames.pass(100);
      expect(scrollable.state.scrollTop, 400);
    });

    test('says what has changed', () {
      final changes = <List<bool>>[];
      store.add(
        scrollable.onScroll.listen((event) {
          changes.add([
            event.widthChanged,
            event.scrollWidthChanged,
            event.scrollLeftChanged,
            event.heightChanged,
            event.scrollHeightChanged,
            event.scrollTopChanged,
          ]);
        }),
      );
      scrollable
        ..setScrollDimensions(width: 10, useRawScrollPositions: false)
        ..setScrollDimensions(scrollWidth: 50, useRawScrollPositions: false)
        ..setScrollPositionNow(scrollLeft: 5)
        ..setScrollDimensions(height: 90, useRawScrollPositions: false)
        ..setScrollDimensions(scrollHeight: 900, useRawScrollPositions: false)
        ..setScrollPositionNow(scrollTop: 5);
      expect(changes, [
        for (var i = 0; i < 6; i++) [for (var j = 0; j < 6; j++) i == j],
      ]);
    });
  });
}
