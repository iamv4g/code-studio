import 'dart:async';

import 'package:donaco/donaco.dart';

import '../scenario.dart';

/// Covers `event.ts`: emitters that share a queue, that can pause and that warn
/// about leaks, with listeners and callbacks that fire, listen, dispose and
/// throw.
///
/// The result is what was called in which order. `debounce` has a scenario of
/// its own.
class EventScenario extends Scenario {
  const EventScenario();

  @override
  String get name => 'event';

  @override
  Object? generate(Rng rng) => {
    'emitters': [
      for (var i = 0; i < 3; i++)
        {
          'isShared': rng.below(2) == 0,
          'kind': rng.below(4),
          'threshold': const [0, 0, 1, 2, 3, 4][rng.below(6)],
          'name': const ['name', 'ab', ''][rng.below(3)],
          // The programs of the callbacks, or null for those that only log.
          'callbacks': [
            for (var i = 0; i < 6; i++) rng.below(6) == 0 ? rng.below(8) : null,
          ],
        },
    ],
    // What the listeners do.
    'programs': [
      for (var i = 0; i < 8; i++)
        [for (var i = rng.below(4); i > 0; i--) _operation(rng)],
    ],
    'operations': [for (var i = rng.below(30); i > 0; i--) _operation(rng)],
  };

  static List<int> _operation(Rng rng) => [
    rng.below(24),
    rng.below(3),
    rng.below(8),
  ];

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final run = _Run(
      (input['emitters']! as List<Object?>).cast(),
      _operations(input['programs']),
    );
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (_, _) => run.log.add('unexpected');
    runZoned(
      () => _operations([input['operations']]).single.forEach(run.apply),
      zoneSpecification: ZoneSpecification(print: (_, _, _, _) {}),
    );
    errorHandler.unexpectedErrorHandler = previous;
    return run.log;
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

class _Run(
  final List<Map<String, Object?>> _options,
  final List<List<List<int>>> _programs,
) {
  final List<Object?> log = [];
  final _queue = EventDeliveryQueue();
  final _listeners = <IDisposable>[];
  int _depth = 0;
  int _calls = 0;

  late final List<Emitter<int>> _emitters = [
    for (final (i, options) in _options.indexed) _create(i, options),
  ];
  late final _filtered = [
    for (final emitter in _emitters) emitter.event.filter((e) => e.isEven),
  ];

  Emitter<int> _create(int id, Map<String, Object?> options) {
    final callbacks = (options['callbacks']! as List<Object?>).cast<int?>();
    void Function() note(int index, String what) => () {
      log.add('$what $id ${_emitters[id].hasListeners}');
      _runProgram(callbacks[index]);
    };
    final kind = options['kind'];
    void onError(Object error, StackTrace _) {
      log.add(_describe(error));
      _runProgram(callbacks[5]);
    }

    final queue = options['isShared']! as bool ? _queue : null;
    final threshold = options['threshold']! as int;
    final name = options['name']! as String;
    if (kind == 3) {
      return PauseableEmitter(
        merge: (events) => events.reduce((a, b) => a + b),
        onListenerError: onError,
        deliveryQueue: queue,
      );
    }
    final create = kind == 2 ? PauseableEmitter<int>.new : Emitter<int>.new;
    return create(
      onWillAddFirstListener: note(0, 'will add first'),
      onDidAddFirstListener: note(1, 'did add first'),
      onDidAddListener: note(2, 'did add'),
      onDidRemoveLastListener: note(3, 'did remove last'),
      onWillRemoveListener: note(4, 'will remove'),
      onListenerError: onError,
      leakWarningThreshold: threshold,
      leakWarningName: name,
      deliveryQueue: queue,
    );
  }

  static Object _describe(Object error) => switch (error) {
    ListenerLeakError(:final listenerCount) => [
      error is ListenerRefusalError,
      listenerCount,
      // The rest depends on the stack traces.
      error.details.split(RegExp('MOST|HINT')).first,
      error.message.split(', ').first,
    ],
    _Thrown() => 'thrown',
    _ => 'error',
  };

  void _runProgram(int? program) {
    if (program == null || _depth > 3 || _calls++ > 40) return;
    _depth++;
    try {
      _programs[program].forEach(_apply);
    } finally {
      _depth--;
    }
  }

  void Function(int? event) _listener(int program) {
    final id = _listeners.length;
    return (event) {
      log.add([id, event]);
      _runProgram(program);
    };
  }

  void apply(List<int> operation) {
    try {
      _apply(operation);
    } on _Thrown {
      log.add('thrown to the caller');
    } on Error {
      log.add('error to the caller');
    }
  }

  void _apply(List<int> operation) {
    final [action, i, j] = operation;
    final emitter = _emitters[i];
    switch (action) {
      case 0 || 1 || 2 || 3 || 4:
        emitter.fire(j);
      case 5 || 6 || 7 || 8 || 9:
        final listener = _listener(j);
        _listeners.add(emitter.event.listen(listener));
      case 10 || 11 || 12:
        if (j < _listeners.length) _listeners[j].dispose();
      case 13:
        if (_listeners.isNotEmpty) _listeners.last.dispose();
      case 14:
        if (j < 2) emitter.dispose();
      case 15:
        if (emitter is PauseableEmitter<int>) {
          emitter.pause();
          log.add(emitter.isPaused);
        }
      case 16:
        if (emitter is PauseableEmitter<int>) {
          emitter.resume();
          log.add(emitter.isPaused);
        }
      case 17:
        if (_depth > 0) throw _Thrown();
      case 18:
        final listener = _listener(j);
        _listeners.add(emitter.event.once().listen(listener));
      case 19:
        final listener = _listener(j);
        _listeners.add(_filtered[i].listen(listener));
      case 20:
        final listener = _listener(j);
        _listeners.add(
          Event.any([emitter.event, _emitters[j % 3].event, Event.none])
              .listen(listener),
        );
      case 21:
        final listener = _listener(j);
        _listeners.add(
          emitter.event
              .chain(
                (chain) => chain
                    .map((e) => e ~/ 2)
                    .latch()
                    .filter((e) => e != j)
                    .reduce<int>((last, e) => (last ?? 0) + e)
                    .forEach((e) => log.add('chain $e')),
              )
              .listen(listener),
        );
      case 22:
        final listener = _listener(j);
        _listeners.add(
          emitter.event.runAndSubscribe(listener, j < 4 ? j : null),
        );
      case _:
        log.add([for (final emitter in _emitters) emitter.hasListeners]);
    }
  }
}
