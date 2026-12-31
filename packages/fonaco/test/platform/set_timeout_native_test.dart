@TestOn('vm')
library;

import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:donaco/donaco.dart' show IDisposable;
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/platform/set_timeout_native.dart';

void main() {
  test('only Windows needs another way to call a function soon', () {
    expect(
      kPlatformSetTimeout0,
      Platform.isWindows ? same(callAfterInput) : isNull,
    );
  });

  test('the messages of keys are those of Windows', () {
    // From "Keyboard Input Notifications" and "PeekMessageW" in Microsoft's documentation.
    // No test can put a key of the user into its queue, which would notice a wrong one.
    expect(kKeyDown, 0x0100, reason: 'WM_KEYDOWN');
    expect(kSystemKeyUp, 0x0105, reason: 'WM_SYSKEYUP');
    expect(kLookAtInput, 0x1c070000, reason: 'QS_INPUT << 16');
  });

  test('only a key counts as one more key', () {
    expect(kPlatformHasMoreKeys, Platform.isWindows ? isNotNull : isNull);
    bool more(int waits, {required bool isThere}) =>
        hasMoreKeys(whatWaits: () => waits, looksForKey: () => isThere);
    expect(more(0, isThere: true), isFalse);
    expect(more(_kKey, isThere: true), isTrue);
    expect(more(kInput, isThere: true), isTrue);
    expect(more(kInput & ~_kKey | kWindowTimer, isThere: true), isFalse);
    // The bit can still stand for the key that is handled.
    expect(more(_kKey, isThere: false), isFalse);
  });

  group('Calls after the input', () {
    const ms = Duration(milliseconds: 1);

    /// What Windows would say.
    late int waits;
    late _Watch watch;

    /// How long each timer waits, in ms.
    late List<int> delays;

    /// How many timers wait now.
    late int timers;
    late CallsAfterInput calls;

    setUp(() {
      waits = 0;
      watch = _Watch();
      delays = [];
      timers = 0;
      calls = runZoned(
        () => CallsAfterInput(whatWaits: () => waits, createWatch: () => watch),
        zoneSpecification: ZoneSpecification(
          createTimer: (_, parent, zone, delay, callback) {
            delays.add(delay.inMilliseconds);
            timers++;
            return _CountedTimer(
              parent.createTimer(zone, delay, () {
                timers--;
                // A pause can take 3 ms on Windows.
                watch.pass(delay * 3);
                callback();
              }),
              () => timers--,
            );
          },
        ),
      );
    });

    Future<List<int>> delaysOf(Future<void> Function() body) async {
      delays.clear();
      await body();
      return [...delays];
    }

    /// Makes [count] calls, each from the one before, that work for [work].
    Future<void> chain(int count, Duration work, {void Function()? onCall}) {
      final done = Completer<void>();
      void next(int left) => calls(() {
        watch.pass(work);
        onCall?.call();
        left == 1 ? done.complete() : next(left - 1);
      });
      next(count);
      return done.future;
    }

    test('pause only for a key that waits', () async {
      expect(await delaysOf(() => chain(2, ms)), [0, 0]);
      waits = _kKey;
      expect(await delaysOf(() => chain(1, ms)), [1]);
      waits = 0;
      watch.pass(ms * 1000);
      expect(await delaysOf(() => chain(2, ms)), [0, 0]);
    });

    test('get their time when the user does not stop', () async {
      waits = _kKey;
      expect(await delaysOf(() => chain(10, ms)), [
        for (var i = 0; i < 10; i++) i % 4 == 0 ? 1 : 0,
      ]);
      // A long call is one that a key had to wait for.
      watch.pass(ms * 4);
      expect(await delaysOf(() => chain(3, ms * 4)), [1, 1, 1]);
    });

    test('pause seldom for a timer of the window', () async {
      waits = kWindowTimer;
      expect(await delaysOf(() => chain(101, ms)), [
        for (var i = 0; i < 101; i++) i % 50 == 0 ? 1 : 0,
      ]);
      waits = kWindowTimer | _kKey;
      watch.pass(ms * 4);
      expect(await delaysOf(() => chain(5, ms)), [1, 0, 0, 0, 1]);
    });

    test('of two files make one pause for both', () async {
      waits = _kKey;
      final order = <String>[];
      final delays = await delaysOf(
        () => Future.wait([
          chain(4, ms * 2, onCall: () => order.add('a')),
          chain(4, ms * 2, onCall: () => order.add('b')),
        ]),
      );
      // Never is there a timer beside the one with the pause.
      expect(delays, [1, 0, 1, 0, 1, 0, 1, 0]);
      expect(order.join(), 'abababab');
    });

    test('go on after an error', () async {
      final done = Completer<void>();
      final errors = <Object>[];
      runZonedGuarded(() {
        CallsAfterInput(whatWaits: () => 0)
          ..call(() => throw StateError('one'))
          ..call(done.complete);
      }, (error, _) => errors.add(error));
      await done.future;
      expect(errors, [isStateError]);
    });

    test('do not come after they were disposed of', () async {
      final done = Completer<void>();
      for (waits in [_kKey, 0]) {
        calls(() => fail('It came')).dispose();
      }
      // Nothing is left behind.
      expect(timers, 0);
      final first = calls(() => fail('It came'));
      late IDisposable third;
      calls(() => third.dispose());
      third = calls(() => fail('It came'));
      final fourth = calls(() => fail('It came'));
      calls(done.complete);
      first
        ..dispose()
        ..dispose();
      expect(timers, 1);
      final made = delays.length;
      fourth.dispose();
      // The one that comes next goes on to wait.
      expect(delays, hasLength(made));
      await done.future;
      await Future<void>.delayed(ms * 20);
      expect(timers, 0);
    });
  });

  test('a zone whose time stands still holds up no other one', () async {
    runZoned(
      () => callAfterInput(() => fail('It came')),
      zoneSpecification: ZoneSpecification(
        createTimer: (_, parent, zone, _, callback) =>
            parent.createTimer(zone, const Duration(days: 1), callback)
              ..cancel(),
      ),
    );
    final done = Completer<Object?>();
    runZoned(
      () => callAfterInput(() => done.complete(Zone.current[#name])),
      zoneValues: {#name: 'one'},
    );
    expect(await done.future, 'one');
  }, skip: !Platform.isWindows);

  test('Windows says whether something waits', () {
    final user32 = DynamicLibrary.open('user32.dll');
    final setTimer = user32
        .lookupFunction<
          IntPtr Function(IntPtr, IntPtr, Uint32, IntPtr),
          int Function(int, int, int, int)
        >('SetTimer');
    final killTimer = user32
        .lookupFunction<Int32 Function(IntPtr, IntPtr), int Function(int, int)>(
          'KillTimer',
        );
    expect(whatWaitsInQueue(), 0);
    expect(kPlatformHasMoreKeys!(), isFalse);
    expect(hasMoreKeys(whatWaits: () => _kKey), isFalse);
    // Only the input counts, so not a key that a program has posted to itself.
    final threadId = DynamicLibrary.open(
      'kernel32.dll',
    ).lookupFunction<Uint32 Function(), int Function()>('GetCurrentThreadId')();
    final post = user32
        .lookupFunction<
          Int32 Function(Uint32, Uint32, IntPtr, IntPtr),
          int Function(int, int, int, int)
        >('PostThreadMessageW');
    expect(post(threadId, kKeyDown, 0x41, 0), isNot(0));
    expect(hasMoreKeys(whatWaits: () => _kKey), isFalse);
    // Nobody can send a key to a test. A timer of Windows waits in the same way.
    final id = setTimer(0, 0, 10, 0);
    try {
      sleep(const Duration(milliseconds: 100));
      expect(whatWaitsInQueue(), kWindowTimer);
      // It is nothing new any more, but still there.
      expect(whatWaitsInQueue(), kWindowTimer);
    } finally {
      killTimer(0, id);
    }
  }, skip: !Platform.isWindows);
}

/// `QS_KEY`
const _kKey = 1;

class _CountedTimer(final Timer _timer, final void Function() _onCancel)
    implements Timer {
  @override
  void cancel() {
    if (_timer.isActive) {
      _onCancel();
    }
    _timer.cancel();
  }

  @override
  bool get isActive => _timer.isActive;

  @override
  int get tick => _timer.tick;
}

/// Its time passes only when the test says so, and only while it runs.
class _Watch implements Stopwatch {
  void pass(Duration time) {
    if (isRunning) {
      elapsed += time;
    }
  }

  @override
  Duration elapsed = Duration.zero;

  @override
  bool isRunning = false;

  @override
  void start() => isRunning = true;

  @override
  void reset() => elapsed = Duration.zero;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
