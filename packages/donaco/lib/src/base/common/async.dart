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
