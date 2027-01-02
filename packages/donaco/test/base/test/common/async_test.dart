import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import 'timers.dart';

void main() {
  group('RunOnceScheduler, not in upstream:', () {
    test('calls once, some time after the last schedule', () {
      withTime((elapse) {
        var calls = 0;
        final scheduler = RunOnceScheduler(
          () => calls++,
          const Duration(milliseconds: 50),
        );
        expect(scheduler.isScheduled, isFalse);
        elapse(100);
        expect(calls, 0);

        scheduler.schedule();
        elapse(49);
        expect((calls, scheduler.isScheduled), (0, true));
        scheduler.schedule();
        elapse(49);
        expect((calls, scheduler.isScheduled), (0, true));
        elapse(1);
        expect((calls, scheduler.isScheduled), (1, false));
        elapse(100);
        expect(calls, 1);

        scheduler.schedule();
        elapse(50);
        expect(calls, 2);
      });
    });

    test('calls nothing after cancel, until the next schedule', () {
      withTime((elapse) {
        var calls = 0;
        final scheduler = RunOnceScheduler(() => calls++, Duration.zero)
          ..cancel()
          ..schedule()
          ..cancel();
        expect(scheduler.isScheduled, isFalse);
        elapse(1);
        expect(calls, 0);
        scheduler.schedule();
        elapse(1);
        expect(calls, 1);
      });
    });

    test('calls nothing after dispose', () {
      withTime((elapse) {
        var calls = 0;
        final scheduler = RunOnceScheduler(() => calls++, Duration.zero)
          ..schedule()
          ..dispose();
        elapse(1);
        scheduler.schedule();
        expect(scheduler.isScheduled, isFalse);
        elapse(1);
        expect(calls, 0);
      });
    });

    test('can be scheduled during the call, where it is not any more', () {
      withTime((elapse) {
        final wasScheduled = <bool>[];
        late final RunOnceScheduler scheduler;
        scheduler = RunOnceScheduler(() {
          wasScheduled.add(scheduler.isScheduled);
          if (wasScheduled.length < 3) {
            scheduler.schedule();
          }
        }, const Duration(milliseconds: 10))..schedule();
        elapse(100);
        expect(wasScheduled, [false, false, false]);
      });
    });
  });

  group('PauseScheduler, not in upstream:', () {
    const pause = Duration(milliseconds: 50);

    test('calls once, after the last schedule, with one timer', () {
      withTimers((timers) {
        final calls = <Duration>[];
        final watch = timers.stopwatch;
        final scheduler = PauseScheduler(
          () => calls.add(watch.elapsed),
          pause,
          sinceLast: watch,
        )..schedule();
        for (var i = 0; i < 9; i++) {
          timers.elapse(30);
          scheduler.schedule();
          expect(timers.activeCount, 1);
        }
        timers.elapse(49);
        expect(calls, isEmpty);
        timers.elapse(1);
        expect(calls, [pause]);
        expect(timers.activeCount, 0);
        timers.elapse(1000);
        expect(calls, hasLength(1));
        scheduler.schedule();
        timers.elapse(50);
        expect(calls, [pause, pause]);
      });
    });

    test('calls at the end of its timer if the pause was long enough', () {
      withTimers((timers) {
        var calls = 0;
        // The clock of the machine, here one that says that much time has gone by.
        final watch = _LateStopwatch();
        PauseScheduler(() => calls++, pause, sinceLast: watch)
          ..schedule()
          ..schedule();
        timers.elapse(50);
        expect(calls, 1);
        expect(timers.activeCount, 0);
      });
    });

    test('calls nothing after cancel, until the next schedule', () {
      withTimers((timers) {
        var calls = 0;
        final scheduler =
            PauseScheduler(() => calls++, pause, sinceLast: timers.stopwatch)
              ..schedule()
              ..schedule()
              ..cancel();
        expect(timers.activeCount, 0);
        scheduler.schedule();
        // What was asked before does not count any more.
        timers.elapse(50);
        expect(calls, 1);
      });
    });

    test(
      'begins anew after cancel, and calls at the very end of the pause',
      () {
        withTimers((timers) {
          final calls = <String>[];
          // The clock of the machine has hardly moved.
          PauseScheduler(() => calls.add('anew'), pause)
            ..schedule()
            ..schedule()
            ..cancel()
            ..schedule();
          timers.elapse(50);
          expect(calls, ['anew']);

          PauseScheduler(
              () => calls.add('at the end'),
              pause,
              sinceLast: timers.stopwatch,
            )
            ..schedule()
            ..schedule();
          Timer(pause, () => calls.add('after it'));
          timers.elapse(50);
          expect(calls, ['anew', 'at the end', 'after it']);
        });
      },
    );

    test('calls nothing after dispose, and can be scheduled in the call', () {
      withTimers((timers) {
        var calls = 0;
        late final PauseScheduler scheduler;
        scheduler = PauseScheduler(() {
          if (++calls == 1) scheduler.schedule();
        }, pause)..schedule();
        timers.elapse(100);
        expect(calls, 2);
        scheduler
          ..schedule()
          ..dispose()
          ..schedule();
        expect(timers.activeCount, 0);
      });
    });

    test('has its own clock if nobody gives one', () {
      withTimers((timers) {
        var calls = 0;
        PauseScheduler(() => calls++, pause)
          ..schedule()
          ..schedule();
        // That of the machine has hardly moved.
        timers.elapse(51);
        expect(calls, 0);
        timers.elapse(50);
        expect(calls, 1);
      });
    });
  });

  group('setTimeout0 and runWhenGlobalIdle, not in upstream:', () {
    test('call later, not at once', () {
      withTime((elapse) {
        final calls = <Object>[];
        setTimeout0(() => calls.add('timeout'));
        runWhenGlobalIdle(calls.add);
        expect(calls, isEmpty);
        elapse(0);
        expect(calls, ['timeout', const Duration(milliseconds: 15)]);
      });
    });

    test('call nothing after dispose', () {
      withTime((elapse) {
        final calls = <Object>[];
        setTimeout0(() => calls.add('timeout')).dispose();
        runWhenGlobalIdle(calls.add).dispose();
        elapse(1);
        expect(calls, isEmpty);
      });
    });

    test(
      'the default for idle time uses the setTimeout0 of the application',
      () {
        final previous = setTimeout0;
        addTearDown(() => setTimeout0 = previous);
        final callbacks = <void Function()>[];
        setTimeout0 = (callback) {
          callbacks.add(callback);
          return Disposable.none;
        };
        Duration? time;
        runWhenGlobalIdle((timeRemaining) => time = timeRemaining);
        callbacks.single();
        expect(time, const Duration(milliseconds: 15));
      },
    );
  });

  group('inParts, not in upstream:', () {
    List<(int, int)> partsOf(int count, {int? length}) {
      final result = <(int, int)>[];
      void work(int from, int to) => result.add((from, to));
      final parts = length == null
          ? inParts(count, work)
          : inParts(count, work, length: length);
      // A stop is asked for with (-1, -1).
      for (final _ in parts) {
        result.add((-1, -1));
      }
      return result;
    }

    const stop = (-1, -1);
    test('stops after each full part', () {
      expect(partsOf(0, length: 3), isEmpty);
      expect(partsOf(2, length: 3), [(0, 2)]);
      expect(partsOf(3, length: 3), [(0, 3), stop]);
      expect(partsOf(7, length: 3), [(0, 3), stop, (3, 6), stop, (6, 7)]);
      expect(partsOf(1024), [(0, 512), stop, (512, 1024), stop]);
    });

    test('does nothing before somebody goes on', () {
      var done = 0;
      final parts = inParts(6, (_, to) => done = to, length: 2).iterator;
      expect(done, 0);
      parts.moveNext();
      expect(done, 2);
    });
  });

  test('TimeSlices, not in upstream: a slice begins after each rest', () async {
    final slices = TimeSlices(length: const Duration(milliseconds: 1));
    expect(TimeSlices(length: Duration.zero).isOver, isTrue);
    expect(TimeSlices(length: const Duration(hours: 1)).isOver, isFalse);
    while (!slices.isOver) {}
    var turns = 0;
    Timer.run(() => turns++);
    await slices.rest();
    expect(turns, 1);
  });
}

class _LateStopwatch() implements Stopwatch {
  @override
  Duration get elapsed => const Duration(seconds: 1);

  @override
  void start() {}

  @override
  void reset() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
