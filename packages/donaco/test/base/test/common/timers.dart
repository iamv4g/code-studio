import 'dart:async';

/// Runs [body] with timers that only [elapse] ends.
void withTime(void Function(void Function(int milliseconds) elapse) body) {
  final timers = <_Timer>[];
  var now = Duration.zero;
  void elapse(int milliseconds) {
    final end = now + Duration(milliseconds: milliseconds);
    while (true) {
      timers.removeWhere((timer) => !timer.isActive);
      final due = timers.where((timer) => timer.at <= end).toList()
        ..sort((a, b) => a.at.compareTo(b.at));
      if (due.isEmpty) {
        break;
      }
      now = due.first.at;
      due.first.fire();
    }
    now = end;
  }

  runZoned(
    () => body(elapse),
    zoneSpecification: ZoneSpecification(
      createTimer: (self, parent, zone, duration, callback) {
        final timer = _Timer(now + duration, callback);
        timers.add(timer);
        return timer;
      },
    ),
  );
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
