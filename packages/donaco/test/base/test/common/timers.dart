import 'dart:async';

/// Runs [body] with timers that only [elapse] ends.
void withTime(void Function(void Function(int milliseconds) elapse) body) =>
    withTimers((timers) => body(timers.elapse));

/// Runs [body] with timers that only [TestTimers.elapse] ends.
void withTimers(void Function(TestTimers timers) body) {
  final timers = TestTimers();
  runZoned(
    () => body(timers),
    zoneSpecification: ZoneSpecification(
      createTimer: (self, parent, zone, duration, callback) =>
          timers._create(duration, callback),
    ),
  );
}

class TestTimers() {
  final List<_Timer> _timers = [];
  Duration _now = Duration.zero;

  /// Shows the time of [elapse].
  late final Stopwatch stopwatch = _Stopwatch(this);

  /// How many are still running.
  int get activeCount => _timers.where((timer) => timer.isActive).length;

  Timer _create(Duration duration, void Function() callback) {
    final timer = _Timer(_now + duration, callback);
    _timers.add(timer);
    return timer;
  }

  void elapse(int milliseconds) {
    final end = _now + Duration(milliseconds: milliseconds);
    while (true) {
      _timers.removeWhere((timer) => !timer.isActive);
      final due = _timers.where((timer) => timer.at <= end).toList()
        ..sort((a, b) => a.at.compareTo(b.at));
      if (due.isEmpty) {
        break;
      }
      _now = due.first.at;
      due.first.fire();
    }
    _now = end;
  }
}

class _Timer(final Duration at, final void Function() _callback)
    implements Timer {
  @override
  bool isActive = true;

  void fire() {
    isActive = false;
    _callback();
  }

  @override
  void cancel() => isActive = false;

  @override
  int get tick => 0;
}

class _Stopwatch(final TestTimers _timers) implements Stopwatch {
  Duration _start = _timers._now;

  @override
  Duration get elapsed => _timers._now - _start;

  @override
  void start() {}

  @override
  void reset() => _start = _timers._now;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
