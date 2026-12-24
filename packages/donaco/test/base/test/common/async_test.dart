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
}
