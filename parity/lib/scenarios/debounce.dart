import 'dart:async';

import 'package:donaco/donaco.dart';

import '../scenario.dart';

/// Covers `Event.debounce` of `event.ts`, with a clock of its own that only
/// moves when an operation says so.
class DebounceScenario extends Scenario {
  const DebounceScenario();

  @override
  String get name => 'debounce';

  @override
  Object? generate(Rng rng) => {
    'delay': const [null, null, 0, 2, 3][rng.below(5)],
    'leading': rng.below(2) == 0,
    'flush': rng.below(2) == 0,
    'doesMergeThrow': rng.below(6) == 0,
    // What the listeners do.
    'programs': [
      for (var i = 0; i < 4; i++)
        [for (var i = rng.below(3); i > 0; i--) _operation(rng)],
    ],
    'operations': [for (var i = rng.below(24); i > 0; i--) _operation(rng)],
  };

  static List<int> _operation(Rng rng) => [rng.below(16), rng.below(5)];

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final log = <Object?>[];
    final clock = _Clock();
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (_, _) => log.add('unexpected');
    runZoned(
      () => _run(input, clock, log),
      zoneSpecification: ZoneSpecification(
        createTimer: (_, _, _, delay, callback) =>
            clock.add(delay.inMilliseconds, callback),
        scheduleMicrotask: (_, _, _, callback) =>
            clock.microtasks.add(callback),
      ),
    );
    errorHandler.unexpectedErrorHandler = previous;
    return log;
  }

  static void _run(
    Map<String, Object?> input,
    _Clock clock,
    List<Object?> log,
  ) {
    final programs = _operations(input['programs']);
    final delay = input['delay'] as int?;
    final emitter = Emitter<int>();
    final store = DisposableStore();
    final event = emitter.event.debounce<int?>(
      (last, e) {
        if (input['doesMergeThrow']! as bool && e == 3) throw _Thrown();
        return (last ?? 0) + e;
      },
      delay: delay == null ? null : Duration(milliseconds: delay),
      leading: input['leading']! as bool,
      flushOnListenerRemove: input['flush']! as bool,
      disposable: store,
    );
    final listeners = <IDisposable?>[];
    var depth = 0;
    var calls = 0;

    void apply(List<int> operation) {
      final [action, i] = operation;
      switch (action) {
        case 0 || 1 || 2 || 3 || 4 || 5:
          emitter.fire(i);
        case 6 || 7 || 8:
          final id = listeners.length;
          listeners.add(null);
          listeners[id] = event.listen((e) {
            log.add([id, e]);
            if (depth > 2 || calls++ > 30) return;
            depth++;
            programs[i % 4].forEach(apply);
            depth--;
          });
        case 9 || 10:
          if (i < listeners.length) listeners[i]?.dispose();
        case 11 || 12:
          if (depth == 0) clock.runMicrotasks();
        case 13 || 14:
          if (depth == 0) clock.advance(i);
        case _:
          if (i == 0) store.dispose();
      }
      log.add([emitter.hasListeners, clock.timers.length]);
    }

    _operations([input['operations']]).single.forEach(apply);
    clock
      ..runMicrotasks()
      ..advance(9);
  }

  static List<List<List<int>>> _operations(Object? value) => [
    for (final list in value! as List<Object?>)
      [
        for (final operation in list! as List<Object?>)
          (operation! as List<Object?>).cast(),
      ],
  ];
}

class _Thrown implements Exception {}

class _Clock {
  int _now = 0;
  final List<_Timer> timers = [];
  final List<void Function()> microtasks = [];

  Timer add(int delay, void Function() callback) {
    final timer = _Timer(this, _now + delay, callback);
    // Behind those of the same time.
    final index = timers.indexWhere((other) => other.time > timer.time);
    timers.insert(index == -1 ? timers.length : index, timer);
    return timer;
  }

  void runMicrotasks() {
    while (microtasks.isNotEmpty) {
      microtasks.removeAt(0)();
    }
  }

  void advance(int time) {
    final end = _now + time;
    // Only with a delay of 0 and listeners that fire could this go on for long.
    while (timers.isNotEmpty && timers.first.time <= end) {
      final timer = timers.removeAt(0);
      _now = timer.time;
      timer.callback();
      runMicrotasks();
    }
    _now = end;
  }
}

class _Timer(
  final _Clock _clock,
  final int time,
  final void Function() callback,
) implements Timer {
  @override
  void cancel() => _clock.timers.remove(this);

  @override
  bool get isActive => _clock.timers.contains(this);

  @override
  int get tick => 0;
}
