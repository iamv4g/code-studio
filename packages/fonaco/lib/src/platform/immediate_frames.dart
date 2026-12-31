import 'dart:async';
import 'dart:collection';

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
/// `port/notes/view.md`. So it is off until the application sets [isEnabled], and it ends
/// by itself when a picture gets lost.
abstract final class ImmediateFrames {
  /// Whether the application wants it. On another system than Windows nothing follows.
  static bool get isEnabled => _isEnabled;
  static bool _isEnabled = false;
  static set isEnabled(bool value) {
    _isEnabled = value;
    _update();
  }

  /// Whether typed text is drawn at once now. That needs an editor with the focus, and
  /// a picture for trial that the engine has shown.
  static bool get isWorking => drawer?.isWorking ?? false;

  /// How many texts have the focus and so can get a letter.
  static int _textCount = 0;
  @visibleForTesting
  static ImmediateFrameDrawer? drawer;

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
      if (kPlatformHasMoreKeys case final hasMoreKeys?
          when ImmediateFrameDrawer.isPossible) {
        drawer = ImmediateFrameDrawer(hasMoreKeys: hasMoreKeys);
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

  /// The engine should have told of a picture and has not. It was drawn once more, and
  /// until the engine tells, nothing is drawn at once.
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
  final Stopwatch Function() _createWatch = Stopwatch.new,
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

  /// Whether the next begin was asked for here, to get a place.
  bool _waitsForPlace = false;

  /// Whether the frame that the engine has begun brings no picture.
  bool _isEmpty = false;
  bool _isAsked = false;

  /// Whether a picture was not drawn because of a key in the queue.
  bool _isHeldBack = false;
  bool _isDrawing = false;

  /// The time of the last begin, on the clock of the engine, and what has passed since.
  Duration _time = Duration.zero;
  late final _sinceBegin = _createWatch();

  /// Since the last picture that was not drawn here.
  late final _sincePicture = _createWatch();
  Timer? _placeTimer;

  /// When each picture was drawn of which the engine has not told, by [_sinceReport].
  final _unreported = Queue<Duration>();
  late final _sinceReport = _createWatch();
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
      _letGo();
      _askForPlace();
    }
  }

  /// Draws what the framework wants to draw, if there is a place for it. Otherwise it
  /// comes with the next frame of the engine, as always.
  void ask() {
    if (isWorking && _hasPlace) {
      _drawSoon();
    }
  }

  void _drawSoon() {
    if (!_isAsked) {
      _isAsked = true;
      _zone.run(
        () => _dispatcher.scheduleWarmUpFrame(
          beginFrame: _begin,
          drawFrame: _draw,
        ),
      );
    }
  }

  void _begin() {
    _isAsked = false;
    final isTrial = _trust == .none;
    if (!_hasPlace ||
        !_isWanted ||
        !_canDraw ||
        // The picture for trial may get lost, so it must not have anything new.
        _binding.hasScheduledFrame == isTrial) {
      return;
    }
    if (!isTrial && _hasMoreKeys()) {
      _holdBack();
      return;
    }
    if (isTrial) {
      _trust = .onTrial;
    }
    _isDrawing = true;
    _hasPlace = false;
    _time += _sinceBegin.elapsed;
    _sinceBegin.reset();
    _binding.handleBeginFrame(_time);
  }

  /// What waits can be that the key of the letter goes up: a remote desktop and a
  /// keyboard on the screen send both at once.
  void _holdBack() {
    if (!_isHeldBack) {
      _isHeldBack = true;
      HardwareKeyboard.instance.addHandler(_onKey);
    }
  }

  void _letGo() {
    if (_isHeldBack) {
      _isHeldBack = false;
      HardwareKeyboard.instance.removeHandler(_onKey);
    }
  }

  bool _onKey(KeyEvent event) {
    if (event is KeyUpEvent) {
      _letGo();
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
      _expectReport();
      _askForPlace();
      if (_binding.hasScheduledFrame) {
        // Its begin can have come between the two steps.
        _dispatcher.scheduleFrame();
      }
    }
  }

  bool get _canDraw =>
      _binding.framesEnabled &&
      _binding.schedulerPhase == .idle &&
      _binding.sendFramesToEngine;

  // ---- The frames of the engine

  void _onBegin(Duration time) {
    // Time never goes back, also when this begin was late.
    if (time > _time) {
      _time = time;
    }
    _sinceBegin
      ..reset()
      ..start();
    // One that nobody here has asked for is of the engine, which wants a picture. While
    // one is drawn here, that is the picture.
    _isEmpty = _isDrawing || _waitsForPlace && !_binding.hasScheduledFrame;
    _waitsForPlace = false;
    if (!_isEmpty) {
      _beginOfFramework(_time);
      return;
    }
    if (_isDrawing) {
      return;
    }
    _hasPlace = true;
    if (_trust == .none && _isWanted) {
      _drawSoon();
    }
  }

  void _onDraw() {
    if (!_isEmpty) {
      _drawOfFramework();
    }
    _isEmpty = false;
  }

  /// Called for each picture, whoever draws it.
  void _onPicture() {
    _hasPlace = false;
    _letGo();
    if (_isDrawing) {
      return;
    }
    final isAlone =
        !_sincePicture.isRunning || _sincePicture.elapsed >= _kQuiet;
    _notePicture();
    if (isAlone) {
      _askForPlace();
    } else if (!_binding.hasScheduledFrame) {
      _placeTimer ??= Timer(_kQuiet, _askWhenQuiet);
    }
  }

  void _notePicture() => _sincePicture
    ..reset()
    ..start();

  /// While pictures follow each other, as with the wheel, there is no begin without one
  /// between them: it would cost more than it brings.
  void _askWhenQuiet() {
    _placeTimer = null;
    final rest = _kQuiet - _sincePicture.elapsed;
    if (rest > Duration.zero) {
      _placeTimer = Timer(rest, _askWhenQuiet);
    } else {
      _askForPlace();
    }
  }

  void _askForPlace() {
    if (_isWanted &&
        _trust != .lost &&
        !_hasPlace &&
        !_waitsForPlace &&
        _binding.framesEnabled) {
      _waitsForPlace = true;
      _dispatcher.scheduleFrame();
    }
  }

  /// The engine asks for a picture by itself after such a change, and the framework does
  /// not know of it. So the next begin has to bring one.
  void _letEngineDraw() {
    _waitsForPlace = false;
    _notePicture();
  }

  @override
  void didChangeMetrics() => _letEngineDraw();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _letEngineDraw();

  // ---- What the engine tells of its pictures

  void _expectReport() {
    if (_unreported.isEmpty) {
      _binding.addTimingsCallback(_onReport);
      _sinceReport
        ..reset()
        ..start();
      _reportTimer = Timer(_kReportTime, _checkReport);
    }
    _unreported.add(_sinceReport.elapsed);
  }

  void _checkReport() {
    final rest = _unreported.first + _kReportTime - _sinceReport.elapsed;
    if (rest > Duration.zero) {
      _reportTimer = Timer(rest, _checkReport);
      return;
    }
    if (_trust == .inDoubt) {
      _trust = .lost;
      _endReports();
      return;
    }
    // Shows what may be lost. The computer can also have slept, or had too much to do.
    _trust = .inDoubt;
    _reportTimer = Timer(_kReportTime, _checkReport);
    _binding.scheduleForcedFrame();
  }

  void _onReport(List<FrameTiming> timings) {
    // Only a picture outside of a frame has the time of its build for that of the frame.
    for (final timing in timings) {
      if (timing.vsyncOverhead == Duration.zero && _unreported.isNotEmpty) {
        _unreported.removeFirst();
      }
    }
    if (_unreported.isEmpty) {
      _endReports();
      _trust = .proven;
    }
  }

  void _endReports() {
    _reportTimer?.cancel();
    _reportTimer = null;
    _unreported.clear();
    _binding.removeTimingsCallback(_onReport);
  }
}

/// After so long without a picture the next one is alone. More than the time from one
/// frame to the next at 60 Hz, and less than from one letter to the next of a key that is
/// held down.
const _kQuiet = Duration(milliseconds: 25);

/// The engine tells of its pictures at least once a second.
const _kReportTime = Duration(milliseconds: 1250);
