import 'dart:async';
import 'dart:collection';
import 'dart:developer' show Timeline;

import 'package:donaco/donaco.dart' show IDisposable, toDisposable;
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'set_timeout_native.dart'
    if (dart.library.js_interop) 'set_timeout_web.dart';

/// Draws typed text on Windows at once, without waiting for the next frame of Flutter.
///
/// This rests on what the engine of Flutter does and nobody promises, see
/// `port/notes/view.md`. So it ends by itself when a picture gets lost, and an application
/// can switch it off.
abstract final class ImmediateFrames {
  /// Whether it is wanted. `initializePlatform` switches it on. On another system than
  /// Windows nothing follows.
  ///
  /// To be set where `runApp` is called: all frames run in that zone from then on.
  static bool get isEnabled => _isEnabled;
  static bool _isEnabled = false;
  static Zone _zone = Zone.current;
  static set isEnabled(bool value) {
    _isEnabled = value;
    _zone = Zone.current;
    _update();
  }

  /// Whether typed text is drawn at once now. That needs an editor with the focus, and
  /// a picture for trial that the engine has told of.
  static bool get isWorking => drawer?.isWorking ?? false;

  /// How many texts have the focus and so can get a letter.
  static int _textCount = 0;
  @visibleForTesting
  static ImmediateFrameDrawer? drawer;
  @visibleForTesting
  static bool Function()? hasMoreKeys = kPlatformHasMoreKeys;

  /// Says that a text can be typed until the result is disposed.
  @internal
  static IDisposable addText() {
    _textCount++;
    _update();
    return toDisposable(() {
      _textCount--;
      _update();
    });
  }

  /// Asks for a picture of what was typed.
  @internal
  static void ask() => drawer?.ask();

  static void _update() {
    final isWanted = _isEnabled && _textCount > 0;
    if (isWanted && drawer == null) {
      if (hasMoreKeys case final hasMoreKeys?
          when ImmediateFrameDrawer.isPossible) {
        drawer = _zone.run(
          () => ImmediateFrameDrawer(hasMoreKeys: hasMoreKeys),
        );
      }
    }
    drawer?.isWanted = isWanted;
  }
}

/// What is known of the engine.
enum _Trust {
  /// Nothing yet: a picture that shows nothing new has to come first.
  none,

  /// That picture is drawn, and nobody has told of it.
  onTrial,
  proven,

  /// The engine should have told of a picture and has not. It is drawn once more, and
  /// until the engine tells of one of the two, nothing is drawn at once.
  inDoubt,

  /// A picture was lost. It stays so.
  lost,
}

/// Draws frames between those of the engine.
///
/// `PlatformDispatcher.scheduleWarmUpFrame` draws at any time, but the engine drops the
/// picture without a word if it has no place for it. It takes a place at each begin of
/// a frame, and keeps it if that frame brings no picture. So this lets such a begin come
/// now and then: after a picture drawn at once it is the one that the framework had
/// asked for already, and after another picture one more.
class ImmediateFrameDrawer({
  /// Whether the user, or a program for them, has pressed more keys already. Then the
  /// text is on its way to another one, and to draw it in between is work for nothing.
  required final bool Function() _hasMoreKeys,

  /// Microseconds on the clock of the engine.
  final int Function() _now = _timelineNow,
}) with WidgetsBindingObserver {
  final WidgetsBinding _binding = WidgetsBinding.instance;
  late final _dispatcher = _binding.platformDispatcher;

  /// Where the frames of the framework run, as the engine starts them there too.
  final _zone = Zone.current;
  late final FrameCallback _beginOfFramework;
  late final VoidCallback _drawOfFramework;

  _Trust _trust = .none;

  /// Whether the engine has a place for a picture.
  bool _hasPlace = false;

  /// When somebody typed last, or a text got the focus.
  int _typedAt = 0;

  /// When a window got another size last.
  int _resizedAt = -_kResize.inMicroseconds;

  /// Whether the next begin was asked for here, to get a place.
  bool _waitsForPlace = false;

  /// Whether the frame that the engine has begun brings no picture.
  bool _isEmpty = false;

  bool _isDrawing = false;

  /// The time of the last frame, and when the engine began one.
  Duration _time = Duration.zero;
  int _beganAt = 0;

  /// When the last picture came that was not drawn here.
  int _pictureAt = 0;
  Timer? _placeTimer;

  /// When each picture was begun here of which the engine has not told.
  final _unreported = Queue<int>();
  Timer? _reportTimer;

  this {
    _binding
      ..ensureFrameCallbacksRegistered()
      ..addPersistentFrameCallback((_) => _onPicture())
      ..addObserver(this);
    _beginOfFramework = _dispatcher.onBeginFrame!;
    _drawOfFramework = _dispatcher.onDrawFrame!;
    _dispatcher
      ..onBeginFrame = _onBegin
      ..onDrawFrame = _onDraw;
  }

  /// Not in a widget test, whose frames do not come from the engine.
  static bool get isPossible {
    final binding = WidgetsBinding.instance..ensureFrameCallbacksRegistered();
    return binding.platformDispatcher.onBeginFrame != null;
  }

  bool get isWorking => _isWanted && _trust == .proven;

  /// Whether a letter can come. If not, nothing is asked of the engine.
  bool get isWanted => _isWanted;
  bool _isWanted = false;
  set isWanted(bool value) {
    if (value != _isWanted) {
      _isWanted = value;
      _typedAt = _now();
      _askForPlace();
    }
  }

  /// Draws what the framework wants to draw, if there is a place for it. Otherwise it
  /// comes with the next frame of the engine, as always.
  ///
  /// It looks for more keys here, while the letter is handled, and not in [_begin]. In
  /// that look Windows can give the window a new size, and then the engine waits for a
  /// picture of it. Within a timer that could not come before the look is over.
  void ask() {
    _typedAt = _now();
    if (!isWorking || !_hasPlace || _isResizing) {
      return;
    }
    if (_hasMoreKeys()) {
      _waitForKey();
    } else {
      _drawSoon();
    }
  }

  /// Asked for twice, the second finds no place.
  void _drawSoon() => _zone.run(
    () => _dispatcher.scheduleWarmUpFrame(beginFrame: _begin, drawFrame: _draw),
  );

  void _begin() {
    final isTrial = _trust == .none;
    if (!_hasPlace ||
        !_isWanted ||
        !_canDraw ||
        // The picture for trial may get lost, so it must not have anything new.
        _binding.hasScheduledFrame == isTrial) {
      return;
    }
    if (isTrial) {
      _trust = .onTrial;
    }
    _isDrawing = true;
    final now = _now();
    _time += Duration(microseconds: now - _beganAt);
    _expectReport(now);
    _binding.handleBeginFrame(_time);
  }

  /// What waits can be that the key of the letter goes up: a remote desktop and a
  /// keyboard on the screen send both at once.
  void _waitForKey() => HardwareKeyboard.instance
    // It can wait already.
    ..removeHandler(_onKey)
    ..addHandler(_onKey);

  bool _onKey(KeyEvent event) {
    if (event is KeyUpEvent) {
      HardwareKeyboard.instance.removeHandler(_onKey);
      ask();
    }
    return false;
  }

  /// Comes after the microtasks of [_begin], as in a frame of the engine.
  void _draw() {
    if (!_isDrawing) {
      return;
    }
    try {
      _binding.handleDrawFrame();
    } finally {
      _isDrawing = false;
      _askForPlace();
      if (_binding.hasScheduledFrame) {
        // Its begin can have come between the two steps.
        _dispatcher.scheduleFrame();
      }
    }
  }

  @override
  void didChangeMetrics() => _resizedAt = _now();

  /// While a window changes its size, the program waits for a picture of each one. More
  /// pictures and begins between them would keep it from its keys. The first letter after
  /// it finds no place yet, unless the cursor has blinked.
  bool get _isResizing => _now() - _resizedAt < _kResize.inMicroseconds;

  /// The engine does not tell of a picture without any size, which it drops.
  bool get _canDraw =>
      _binding.schedulerPhase == .idle &&
      _binding.sendFramesToEngine &&
      !_dispatcher.views.any((view) => view.physicalSize.isEmpty);

  // ---- The frames of the engine

  void _onBegin(Duration time) {
    // Time never goes back, also when this begin was late.
    if (time > _time) {
      _time = time;
    }
    _beganAt = _now();
    // One that nobody here has asked for is of the engine, which wants a picture. While
    // one is drawn here, that is the picture.
    _isEmpty = _isDrawing || _waitsForPlace && !_binding.hasScheduledFrame;
    _waitsForPlace = false;
    if (!_isEmpty) {
      _beginOfFramework(_time);
      return;
    }
    _hasPlace = true;
    _drawForTrial();
  }

  void _drawForTrial() {
    if (_trust == .none) {
      _drawSoon();
    }
  }

  void _onDraw() {
    if (!_isEmpty) {
      _drawOfFramework();
    }
  }

  /// Called for each picture, whoever draws it.
  void _onPicture() {
    _hasPlace = false;
    if (_isDrawing) {
      return;
    }
    final last = _pictureAt;
    _pictureAt = _now();
    if (_pictureAt - last >= _kQuiet.inMicroseconds) {
      _askForPlace();
    } else if (_needsPlace && !_binding.hasScheduledFrame) {
      _placeTimer ??= Timer(_kQuiet, _askWhenQuiet);
    }
  }

  /// While pictures follow each other, as with the wheel, there is no begin without one
  /// between them: it would cost more than it brings.
  void _askWhenQuiet() {
    _placeTimer = null;
    final rest = _pictureAt + _kQuiet.inMicroseconds - _now();
    if (rest > 0) {
      _placeTimer = Timer(Duration(microseconds: rest), _askWhenQuiet);
    } else {
      _askForPlace();
    }
  }

  bool get _needsPlace =>
      _isWanted &&
      _trust != .lost &&
      !_isResizing &&
      _now() - _typedAt < _kPause.inMicroseconds;

  void _askForPlace() {
    if (_hasPlace) {
      _drawForTrial();
    } else if (_needsPlace && !_waitsForPlace && _binding.framesEnabled) {
      _waitsForPlace = true;
      _dispatcher.scheduleFrame();
    }
  }

  // ---- What the engine tells of its pictures

  /// Has to come before the picture: if nobody listens when that is drawn, the engine
  /// never tells of it.
  void _expectReport(int now) {
    if (_unreported.isEmpty) {
      _binding.addTimingsCallback(_onReport);
      _reportTimer = Timer(_kReportTime, _checkReport);
    }
    _unreported.add(now);
  }

  /// Shows what may be lost. That is not certain: the computer can also have slept, or
  /// had too much to do.
  void _checkReport() {
    final rest = _unreported.first + _kReportTime.inMicroseconds - _now();
    if (rest > 0) {
      _reportTimer = Timer(Duration(microseconds: rest), _checkReport);
    } else {
      _trust = .inDoubt;
      _binding.scheduleFrame();
    }
  }

  /// The engine tells of its pictures in their order. So one is lost when it tells of
  /// a later one first.
  void _onReport(List<FrameTiming> timings) {
    for (final timing in timings) {
      final time = timing.timestampInMicroseconds(.buildStart);
      if (_unreported.isEmpty || time < _unreported.first) {
        continue;
      }
      _unreported.removeFirst();
      // Only one outside of a frame has the time of its build for that of the frame.
      final isImmediate = timing.vsyncOverhead == Duration.zero;
      final isLater = _unreported.isNotEmpty && time >= _unreported.first;
      if (!isImmediate || isLater) {
        _trust = .lost;
        _unreported.clear();
      }
    }
    if (_unreported.isEmpty) {
      _reportTimer?.cancel();
      _binding.removeTimingsCallback(_onReport);
      if (_trust != .lost) {
        _trust = .proven;
      }
    }
  }
}

int _timelineNow() => Timeline.now;

/// After so long without a picture the next one is alone. More than the time from one
/// frame to the next at 60 Hz, and less than from one letter to the next of a key that is
/// held down.
const _kQuiet = Duration(milliseconds: 25);

/// After so long without a letter a cursor that blinks does not ask for a place each time.
/// The next letter comes with the frame of the engine then, and those after it at once.
const _kPause = Duration(seconds: 10);

/// After so long without another size a window has the one that it will keep. More than
/// Windows waits for a picture of a new size.
const _kResize = Duration(milliseconds: 150);

/// The engine tells of its pictures at least once a second.
const _kReportTime = Duration(milliseconds: 1250);
