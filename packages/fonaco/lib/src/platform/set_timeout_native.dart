import 'dart:async';
import 'dart:collection';
import 'dart:ffi';
import 'dart:io';

import 'package:donaco/donaco.dart' show IDisposable;
import 'package:flutter/foundation.dart' show visibleForTesting;

/// Outside of a browser nothing delays a timer, so that the one of `donaco` stays, but
/// on Windows it would not let a key through.
final IDisposable Function(void Function() callback)? kPlatformSetTimeout0 =
    Platform.isWindows ? callAfterInput : null;

/// Each zone has its own, as it says when its timers come: in a test one can stand still
/// for good, and nobody else may wait for it. An application has only one that matters.
final _callsOfZone = Expando<CallsAfterInput>();

IDisposable callAfterInput(void Function() callback) =>
    (_callsOfZone[Zone.current] ??= CallsAfterInput())(callback);

/// Calls functions soon, one after the other, and lets the keys and the mouse through
/// between them.
///
/// Windows gives a program the messages that it posts to itself before those of the user.
/// A timer without delay is such a message in Flutter. So while one starts the other, as
/// for the colors of a large file, no key would come before the last of them. Only a pause
/// lets it through, and only if nothing else is posted meanwhile: all calls of a zone share
/// one timer, as two large files can get their colors at the same time.
///
/// While nothing waits there is no pause, as it would make all of this slower. And when the
/// user does not stop, as with a mouse that moves, there is only one in [_kBetweenPauses], so
/// that the calls get their time.
class CallsAfterInput({
  /// Says what waits, as bits of [kInput] and [kWindowTimer].
  final int Function() _whatWaits = whatWaitsInQueue,
  Stopwatch Function() createWatch = Stopwatch.new,
}) {
  /// What runs since the last pause. There was none yet if it does not run.
  final Stopwatch _sincePause = createWatch();

  /// Where the timers and the calls run.
  final _zone = Zone.current;

  final _calls = Queue<_WaitingCall>();

  /// The one for the first of [_calls].
  Timer? _timer;

  /// Whether a call runs. The timer for the next one starts after it.
  bool _isRunning = false;

  /// Calls a function after those that wait already.
  IDisposable call(void Function() callback) {
    final call = _WaitingCall(this, callback);
    _calls.add(call);
    if (_calls.length == 1 && !_isRunning) {
      _startTimer();
    }
    return call;
  }

  void _cancel(_WaitingCall call) {
    final isFirst = _calls.isNotEmpty && identical(_calls.first, call);
    if (_calls.remove(call) && isFirst && !_isRunning) {
      _timer?.cancel();
      _startTimer();
    }
  }

  bool get _needsPause {
    final isFirst = !_sincePause.isRunning;
    final time = _sincePause.elapsed;
    if (!isFirst && time < _kBetweenPauses) {
      return false;
    }
    final waits = _whatWaits();
    return waits & kInput != 0 ||
        waits & kWindowTimer != 0 && (isFirst || time >= _kBetweenTimers);
  }

  void _startTimer() {
    if (_calls.isEmpty) {
      return;
    }
    final pauses = _needsPause;
    _timer = _zone.run(
      () => Timer(pauses ? const Duration(milliseconds: 1) : Duration.zero, () {
        if (pauses) {
          _sincePause
            ..reset()
            ..start();
        }
        _isRunning = true;
        try {
          _calls.removeFirst()._callback();
        } finally {
          _isRunning = false;
          _startTimer();
        }
      }),
    );
  }
}

/// Half a frame at 120 Hz. So long a key can wait when another came just before it, and
/// for the call that runs then.
const _kBetweenPauses = Duration(milliseconds: 4);

/// Like the timer of `donaco` it does not count as a leak: it ends by itself.
class _WaitingCall(
  final CallsAfterInput _calls,
  final void Function() _callback,
) implements IDisposable {
  @override
  void dispose() => _calls._cancel(this);
}

/// How often a timer of the window comes at least when nothing else waits.
const _kBetweenTimers = Duration(milliseconds: 50);

/// `QS_INPUT`: keys, the mouse, touch and pen.
@visibleForTesting
const kInput = 0x1c07;

/// `QS_TIMER`. With a timer of the window the engine moves a scroll of the touchpad on, and
/// Windows gives it to the program even after the input. It runs all the time, also when
/// nobody scrolls, and a pause in which nothing else comes can last 15 ms.
@visibleForTesting
const kWindowTimer = 0x0010;

/// The upper half says what is in the queue now. So what somebody has taken out of it
/// does not count, and what somebody has only looked at still does. The lower half, what
/// has come since the last call, is not of use here: it forgets what waits for longer.
///
/// It knows only the thread that calls it. In an application whose Dart runs beside the
/// thread of the window nothing ever waits here, and there no key has to.
@visibleForTesting
int whatWaitsInQueue() => _getQueueStatus(kInput | kWindowTimer) >> 16;

/// `QS_KEY`, a part of [kInput].
const _kKey = 0x0001;

final bool Function()? kPlatformHasMoreKeys = Platform.isWindows
    ? hasMoreKeys
    : null;

/// Whether more keys are in the queue already. A key that the engine gives back to the
/// system does not go through it, and so is none of them.
///
/// While a key is handled, `QS_KEY` still stands for that one: Windows takes the bit away
/// only when somebody looks for the next. So [looksForKey] does that.
bool hasMoreKeys({
  int Function() whatWaits = whatWaitsInQueue,
  bool Function() looksForKey = _looksForKey,
}) => whatWaits() & _kKey != 0 && looksForKey();

/// Only looks at the input, and takes nothing out. The messages that other programs send
/// stay where they are, as they would be handled here, in the middle of something else.
bool _looksForKey() =>
    _peekMessage(_message, nullptr, kKeyDown, kSystemKeyUp, kLookAtInput) != 0;

/// `WM_KEYDOWN`. From here to [kSystemKeyUp] all messages are of keys.
@visibleForTesting
const kKeyDown = 0x0100;

/// `WM_SYSKEYUP`
@visibleForTesting
const kSystemKeyUp = 0x0105;

/// `PM_NOREMOVE | PM_QS_INPUT`
@visibleForTesting
const kLookAtInput = kInput << 16;

/// Room for one `MSG`, which nobody reads.
final Pointer<Void> _message = DynamicLibrary.open('ole32.dll')
    .lookupFunction<Pointer<Void> Function(Size), Pointer<Void> Function(int)>(
      'CoTaskMemAlloc',
    )(64);

/// Not a leaf, so that nothing breaks if a message is handled within it after all.
final _peekMessage = DynamicLibrary.open('user32.dll')
    .lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Void>, Uint32, Uint32, Uint32),
      int Function(Pointer<Void>, Pointer<Void>, int, int, int)
    >('PeekMessageW');

final _getQueueStatus = DynamicLibrary.open('user32.dll')
    .lookupFunction<Uint32 Function(Uint32), int Function(int)>(
      'GetQueueStatus',
      isLeaf: true,
    );
