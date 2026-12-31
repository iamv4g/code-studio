import 'dart:async';
import 'dart:ui';

import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_test/flutter_test.dart' show TestPlatformDispatcher;

/// A time that passes only when a test says so.
class TestTime {
  Duration now = Duration.zero;
  final List<_Event> _events = [];

  /// Where the timers and the watches go by this time.
  late final Zone zone = Zone.root.fork(
    specification: ZoneSpecification(
      createTimer: (_, _, zone, delay, callback) =>
          at(now + delay, () => zone.run(callback)),
      handleUncaughtError: (_, _, _, error, stack) => _error ??= (error, stack),
    ),
  );

  /// The first one that nobody has caught. The test that lets the time pass gets it, as
  /// otherwise it would end the program and no test would fail.
  (Object, StackTrace)? _error;

  bool get hasEvents => _events.isNotEmpty;
  int get eventCount => _events.length;

  Timer at(Duration time, FutureOr<void> Function() callback) {
    final event = _Event(this, time, callback);
    final index = _events.indexWhere((it) => it.at > time);
    _events.insert(index < 0 ? _events.length : index, event);
    return event;
  }

  Future<void> pass(Duration duration) async {
    final end = now + duration;
    while (_events.isNotEmpty && _events.first.at <= end) {
      final event = _events.removeAt(0);
      if (event.at > now) {
        now = event.at;
      }
      await _run(event.callback);
      await microtasks();
      if (_error case (final error, final stack)) {
        _error = null;
        Error.throwWithStackTrace(error, stack);
      }
    }
    now = end;
  }

  Future<void> _run(FutureOr<void> Function() callback) => zone.run(() async {
    try {
      await callback();
    } catch (error, stack) {
      _error ??= (error, stack);
    }
  });

  /// Lets all of them run, also those that others start.
  static Future<void> microtasks() => Zone.root.run(() => Future(() {}));
}

class _Event(
  final TestTime _time,
  final Duration at,
  final FutureOr<void> Function() callback,
) implements Timer {
  @override
  void cancel() => _time._events.remove(this);

  @override
  bool get isActive => _time._events.contains(this);

  @override
  int get tick => 0;
}

/// A picture of [content], and whether it came outside of the frames of the engine.
typedef TestPicture = ({Duration at, Object? content, bool isImmediate});

/// Flutter's engine as far as it concerns frames, after `animator.cc` and `shell.cc` of
/// 3.50.3: one window, and a thread that draws and is never behind.
class TestEngine(final TestTime _time) extends TestPlatformDispatcher {
  this : super(platformDispatcher: PlatformDispatcher.instance);

  static const turn = Duration(microseconds: 16667);

  /// Whether a begin without a picture leaves its place to the next one. An engine that
  /// does not is another one than that of 3.50.3.
  bool keepsPlace = true;

  /// Whether the next picture finds no place, for a reason that nobody can see.
  bool losesNext = false;

  final List<TestPicture> pictures = [];
  final List<Object?> lost = [];
  int beginCount = 0;

  /// Where the last picture outside of a frame was asked for.
  Zone? warmUpZone;

  bool _isRequested = false;
  Timer? _request;
  bool _hasPlace = false;
  bool _isInFrame = false;
  List<FrameTiming> _unreported = [];
  bool _willReport = false;

  bool get hasRequest => _isRequested;

  @override
  FrameCallback? onBeginFrame;

  @override
  VoidCallback? onDrawFrame;

  @override
  TimingsCallback? onReportTimings;

  @override
  void scheduleFrame() {
    if (_isRequested) {
      return;
    }
    _isRequested = true;
    _request = _time.at(
      turn * (_time.now.inMicroseconds ~/ turn.inMicroseconds + 1),
      () async {
        beginNow(_time.now + turn);
        await TestTime.microtasks();
        drawNow();
      },
    );
  }

  /// Begins the frame that was asked for before its time.
  void beginNow(Duration target) {
    _request?.cancel();
    _isRequested = false;
    _hasPlace = true;
    beginCount++;
    _isInFrame = true;
    onBeginFrame!(target);
  }

  /// The second step after [beginNow].
  void drawNow() {
    onDrawFrame!();
    _isInFrame = false;
    if (!keepsPlace) {
      _hasPlace = false;
    }
  }

  @override
  void scheduleWarmUpFrame({
    required VoidCallback beginFrame,
    required VoidCallback drawFrame,
  }) {
    warmUpZone = Zone.current;
    Timer.run(beginFrame);
    Timer.run(drawFrame);
  }

  /// To be called for each picture that the framework makes.
  void render(Object? content) {
    if (!_hasPlace || losesNext) {
      losesNext = false;
      lost.add(content);
      return;
    }
    _hasPlace = false;
    final isImmediate = !_isInFrame;
    pictures.add((at: _time.now, content: content, isImmediate: isImmediate));
    if (onReportTimings == null) {
      return;
    }
    final now = _time.now.inMicroseconds + (isImmediate ? 0 : 50);
    _unreported.add(
      FrameTiming(
        vsyncStart: _time.now.inMicroseconds,
        buildStart: now,
        buildFinish: now,
        rasterStart: now,
        rasterFinish: now,
        rasterFinishWallTime: now,
      ),
    );
    if (!_willReport) {
      _willReport = true;
      _time.at(_time.now + const Duration(seconds: 1), _report);
    }
  }

  bool _isHeld = false;

  /// Tells of nothing until [releaseReports].
  void holdReports() => _isHeld = true;

  void releaseReports() {
    _isHeld = false;
    _report();
  }

  void _report() {
    if (_isHeld) {
      return;
    }
    _willReport = false;
    final timings = _unreported;
    _unreported = [];
    onReportTimings?.call(timings);
  }
}

/// The binding of an application in a release build, on a [TestEngine].
class TestEngineBinding(final TestEngine engine) extends WidgetsFlutterBinding {
  @override
  TestEngine get platformDispatcher => engine;

  /// How many hear of the pictures. Flutter itself does only outside of a release build.
  int timingsListenerCount = -1;

  @override
  void addTimingsCallback(TimingsCallback callback) {
    if (timingsListenerCount++ >= 0) {
      super.addTimingsCallback(callback);
    }
  }

  @override
  void removeTimingsCallback(TimingsCallback callback) {
    timingsListenerCount--;
    super.removeTimingsCallback(callback);
  }

  /// Whether the application holds its first picture back.
  bool isDeferred = false;

  @override
  bool get sendFramesToEngine => !isDeferred;
}
