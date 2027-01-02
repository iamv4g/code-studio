import 'dart:async';

import 'lifecycle.dart';
import 'platform.dart';

/// Calls a function once, some time after the last [schedule].
class RunOnceScheduler(
  final void Function() _runner,

  /// The time between [schedule] and the call.
  final Duration delay,
) implements IDisposable {
  Timer? _timer;
  bool _isDisposed = false;

  /// Cancels the call. Nothing is called any more after that, also not after
  /// another [schedule].
  @override
  void dispose() {
    cancel();
    _isDisposed = true;
  }

  /// Cancels the call, if one is scheduled.
  void cancel() {
    _timer?.cancel();
    _timer = null;
  }

  /// Schedules a call, in the place of the one that is scheduled already.
  void schedule() {
    cancel();
    if (!_isDisposed) {
      _timer = Timer(delay, _run);
    }
  }

  /// Whether a call is still to come. It is false during the call.
  bool get isScheduled => _timer != null;

  void _run() {
    _timer = null;
    _runner();
  }
}

/// Calls a function once, when there was no [schedule] for the time of a pause.
///
/// It is for what is asked for again and again: unlike that of [RunOnceScheduler] a call
/// starts a timer only if none runs, and otherwise only looks at the clock.
class PauseScheduler(
  final void Function() _runner,

  /// The time between the last [schedule] and the call.
  final Duration pause, {

  /// Shows the time since the last [schedule]; for a test another clock than that of the
  /// machine.
  Stopwatch? sinceLast,
}) implements IDisposable {
  final Stopwatch _sinceLast = (sinceLast ?? Stopwatch())..start();
  Timer? _timer;
  bool _isAskedAgain = false;
  bool _isDisposed = false;

  /// Cancels the call for good, see [RunOnceScheduler.dispose].
  @override
  void dispose() {
    cancel();
    _isDisposed = true;
  }

  /// Cancels the call, if one is scheduled.
  void cancel() {
    _timer?.cancel();
    _timer = null;
    _isAskedAgain = false;
  }

  /// Schedules a call, in the place of the one that is scheduled already.
  void schedule() {
    if (_isDisposed) return;
    _sinceLast.reset();
    if (_timer == null) {
      _timer = Timer(pause, _run);
    } else {
      _isAskedAgain = true;
    }
  }

  void _run() {
    _timer = null;
    if (_isAskedAgain) {
      _isAskedAgain = false;
      final left = pause - _sinceLast.elapsed;
      if (left > Duration.zero) {
        _timer = Timer(left, _run);
        return;
      }
    }
    _runner();
  }
}

/// Cuts work that takes long into slices, between which everything else has its turn.
///
/// Ask for [isOver] after some steps, and then wait for [rest].
class TimeSlices({final Duration length = const Duration(milliseconds: 4)}) {
  final Stopwatch _clock = Stopwatch()..start();

  bool get isOver => _clock.elapsed >= length;

  Future<void> rest() async {
    await Future<void>.delayed(Duration.zero);
    _clock.reset();
  }
}

/// Does [work] on [count] things, [length] of them at a time, and can stop after each full
/// part. What is shorter is done at once, also if the machine is busy.
Iterable<void> inParts(
  int count,
  void Function(int from, int to) work, {
  int length = 512,
}) sync* {
  var from = 0;
  for (; count - from >= length; from += length) {
    work(from, from + length);
    yield null;
  }
  if (from < count) work(from, count);
}

/// Calls a function when nothing more important is to be done, with the time
/// that it may take. A function that takes more holds up the user. Disposing of
/// the result cancels the call.
///
/// Pure Dart does not know when that is, so the default calls it as soon as the
/// event loop had a turn, and gives it the time of one frame. The view package
/// knows its frames and sets something better before it uses the editor.
IDisposable Function(void Function(Duration timeRemaining) callback)
runWhenGlobalIdle = _runSoon;

IDisposable _runSoon(void Function(Duration timeRemaining) callback) =>
    // one frame at 64fps
    setTimeout0(() => callback(const Duration(milliseconds: 15)));
