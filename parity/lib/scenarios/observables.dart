import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/base/common/event.dart';
import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:donaco/src/base/common/observable.dart';

import '../scenario.dart';

const _sources = 4;
const _nodes = 9;
const _reactions = 5;

/// Covers `observable.ts`: a random graph of values, signals, derived values
/// and reactions, and a sequence of changes to it.
///
/// The result is everything that happened, in its order. What is computed can
/// change the values, throw, and dispose of a reaction.
///
/// `recomputeInitiallyAndOnChange` gets a function only for what does not throw
/// or stays observed. If it is disposed of within a transaction that also makes
/// the computation throw, upstream lets the error out of the transaction and
/// leaves the other observers without the end of their update; the port reports
/// it.
///
/// A `beforeUpdate` of a change tracker that itself throws is left out, because
/// upstream then never ends. The tests in Dart cover it.
class ObservablesScenario extends Scenario {
  const ObservablesScenario();

  @override
  String get name => 'observables';

  @override
  Object? generate(Rng rng) => {
    'sources': [for (var i = 0; i < _sources; i++) rng.below(6)],
    'deriveds': [
      for (var i = _sources; i < _nodes; i++)
        {
          'kind': rng.below(6),
          'isKept': rng.below(4) == 0,
          'throws': rng.below(4) == 0,
          'steps': _generateSteps(rng, i),
          'tracked': [rng.below(i), rng.below(i)],
        },
    ],
    'reactions': [
      for (var i = 0; i < _reactions; i++)
        {
          'kind': rng.below(15),
          'steps': _generateSteps(rng, _nodes),
          'tracked': [rng.below(_nodes), rng.below(_nodes)],
        },
    ],
    'operations': [
      for (var i = 2 + rng.below(12); i > 0; i--)
        [
          for (var i = rng.below(3) == 0 ? 1 + rng.below(5) : 1; i > 0; i--)
            [rng.below(16), rng.below(_nodes), rng.below(5)],
        ],
    ],
  };

  /// Steps that use only nodes below [end], so that there is no cycle.
  static List<List<int>> _generateSteps(Rng rng, int end) => [
    [0, rng.below(end)],
    for (var i = rng.below(5); i > 0; i--) [rng.below(16), rng.below(end)],
  ];

  @override
  Object? run(Object? input) => _Run(input! as Map<String, Object?>).run();
}

class _Run {
  _Run(this._input);

  final Map<String, Object?> _input;
  final List<Object?> _log = [];
  final List<IObservable<Object?>> _observables = [];
  final List<void Function(int value, ITransaction? tx, int? change)> _setters =
      [];
  final List<IDisposable?> _running = List.filled(_reactions, null);

  /// How often a computation may still change a value.
  int _budget = 12;

  Object? run() {
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (error, _) =>
        _log.add(['error', _messageOf(error)]);
    try {
      _createNodes();
      for (final (index, operation)
          in (_input['operations']! as List<Object?>).indexed) {
        _log.add(['operation', index]);
        final steps = (operation! as List<Object?>).cast<List<Object?>>();
        try {
          if (steps.length == 1) {
            _operate(steps.single.cast(), null);
          } else {
            transaction((tx) {
              for (final step in steps) {
                _operate(step.cast(), tx);
              }
            });
          }
        } catch (error) {
          _log.add(['threw', _messageOf(error)]);
        }
      }
      return _log;
    } finally {
      errorHandler.unexpectedErrorHandler = previous;
    }
  }

  static String _messageOf(Object error) => switch (error) {
    final BugIndicatingError error => error.message,
    final String text => text,
    _ => 'other $error',
  };

  static int _number(Object? value) => value is int ? value : 0;

  void _createNodes() {
    for (final kind in (_input['sources']! as List<Object?>).cast<int>()) {
      switch (kind) {
        case 0 || 1:
          final value = ObservableValue<int>(kind);
          _observables.add(value);
          _setters.add((v, tx, _) => value.set(v, tx));
        case 2:
          final value = ObservableValueWithChange<int, int>(0);
          _observables.add(value);
          _setters.add(value.set);
        case 3:
          final signal = ObservableSignal<int>();
          _observables.add(signal);
          _setters.add((_, tx, change) => signal.trigger(tx, change));
        case 4:
          final emitter = Emitter<int>();
          _observables.add(observableSignalFromEvent(emitter.event));
          _setters.add((v, _, _) => emitter.fire(v));
        case _:
          final emitter = Emitter<int>();
          var current = 1;
          _observables.add(
            observableFromEvent(emitter.event, (args) {
              _log.add(['value of event', args]);
              return current;
            }),
          );
          _setters.add((v, _, _) {
            current = v;
            emitter.fire(v);
          });
      }
    }
    for (final (index, derived)
        in (_input['deriveds']! as List<Object?>).indexed) {
      derived as Map<String, Object?>;
      final node = _createDerived(_sources + index, derived);
      _observables.add(node);
      if (derived['isKept']! as bool) {
        keepObserved(node);
      }
    }
  }

  IObservable<Object?> _createDerived(int id, Map<String, Object?> input) {
    final steps = _stepsOf(input);
    final canThrow = input['throws']! as bool;
    int? compute(IReader reader, [void Function(int change)? report]) =>
        _follow('derived $id', steps, reader, canThrow: canThrow, report);
    return switch (input['kind']! as int) {
      0 || 1 => derived<int?>(compute),
      2 => derived<int?>(
        compute,
        equals: (a, b) => (a ?? 0) % 3 == (b ?? 0) % 3,
        onLastObserverRemoved: () => _log.add(['unobserved', id]),
      ),
      3 => _trackedOf(
        input,
      ).first.map<int?>((value, reader) => _number(value) + compute(reader)!),
      _ => derivedHandleChanges<int?, RecordedChanges, int>((reader, changes) {
        _logChanges('derived $id', changes);
        return compute(reader, reader.reportChange);
      }, changeTracker: recordChanges(_trackedOf(input))),
    };
  }

  static List<List<int>> _stepsOf(Map<String, Object?> input) => [
    for (final step in input['steps']! as List<Object?>)
      (step! as List<Object?>).cast(),
  ];

  /// Two different observables, or one.
  List<IObservable<Object?>> _trackedOf(Map<String, Object?> input) => {
    for (final id in (input['tracked']! as List<Object?>).cast<int>())
      _observables[id],
  }.toList();

  void _logChanges(String who, RecordedChanges changes) => _log.add([
    who,
    'changes',
    for (final (:observable, :change) in changes.changes)
      [
        _observables.indexOf(observable),
        change,
        _number(changes.valueOf(observable)),
      ],
  ]);

  int _follow(
    String who,
    List<List<int>> steps,
    IReader reader,
    void Function(int change)? report, {
    required bool canThrow,
  }) {
    _log.add([who, 'start']);
    var sum = 0;
    for (final [action, id] in steps) {
      switch (action) {
        case 0 || 1 || 2 || 3 || 4:
          sum += _number(_observables[id].read(reader));
        case 5 || 6 || 7:
          if (sum.isOdd) {
            sum += _number(_observables[id].read(reader));
          }
        case 8:
          sum += _number(_observables[id].get());
        case 9 || 10:
          if (_budget > 0) {
            _budget--;
            _log.add([who, 'sets', id % _sources]);
            _setters[id % _sources](sum % 5, null, sum.isOdd ? sum : null);
          }
        case 11:
          if (canThrow && sum % 5 == id % 3) {
            throw '$who has $sum';
          }
        case 12:
          reader.store.add(toDisposable(() => _log.add([who, 'store', sum])));
        case 13:
          reader.delayedStore.add(
            toDisposable(() => _log.add([who, 'delayed store', sum])),
          );
        case 14:
          report?.call(sum);
        case _:
          // Only a reaction can end one, itself included.
          if (id >= _sources + 2 && who.startsWith('reaction')) {
            _stop(id % _reactions);
          }
      }
    }
    _log.add([who, 'end', sum]);
    return sum;
  }

  void _operate(List<int> operation, ITransaction? tx) {
    final [action, id, value] = operation;
    switch (action) {
      case 0 || 1 || 2 || 3 || 4 || 5 || 6 || 7:
        _setters[id % _sources](value, tx, action < 2 ? value : null);
      case 8 || 9 || 10:
        _log.add(['get', id, _number(_observables[id].get())]);
      case 11:
        _stop(id % _reactions);
      case _:
        _start(id % _reactions);
    }
  }

  void _stop(int index) {
    final running = _running[index];
    _running[index] = null;
    running?.dispose();
  }

  void _start(int index) {
    if (_running[index] != null) {
      return;
    }
    final input =
        (_input['reactions']! as List<Object?>)[index]! as Map<String, Object?>;
    final steps = _stepsOf(input);
    final tracked = _trackedOf(input);
    final target = tracked.first;
    final who = 'reaction $index';
    void log(Object? value) => _log.add([who, _number(value)]);
    void follow(IReader reader) =>
        _follow(who, steps, reader, null, canThrow: true);
    _running[index] = switch (input['kind']! as int) {
      0 || 1 || 2 || 3 || 4 => autorun(follow),
      5 || 6 => autorunHandleChanges((reader, changes) {
        _logChanges(who, changes);
        follow(reader);
      }, changeTracker: recordChanges(tracked)),
      14 => autorunHandleChanges((reader, changes) {
        _log.add([who, changes]);
        follow(reader);
      }, changeTracker: _PickyTracker()),
      7 => runOnChange<Object?, int>(target, (value, previous, deltas) {
        _log.add([who, _number(value), _number(previous), deltas]);
      }),
      8 when _canThrowUnobserved((input['tracked']! as List<Object?>).first!) =>
        keepObserved(target),
      8 => recomputeInitiallyAndOnChange(target, log),
      9 => recomputeInitiallyAndOnChange(target),
      10 => Event.fromObservable(target).listen(log),
      11 => Event.fromObservableLight(target).listen((_) => log(1)),
      12 => keepObserved(target),
      _ => _observe(target, _LoggingObserver(who, _log)),
    };
  }

  bool _canThrowUnobserved(Object id) {
    if (id is! int || id < _sources) {
      return false;
    }
    final derived =
        (_input['deriveds']! as List<Object?>)[id - _sources]!
            as Map<String, Object?>;
    return derived['throws']! as bool && !(derived['isKept']! as bool);
  }

  static IDisposable _observe(
    IObservable<Object?> observable,
    IObserver observer,
  ) {
    observable
      ..addObserver(observer)
      ..reportChanges();
    return toDisposable(() => observable.removeObserver(observer));
  }
}

/// Records all changes, and wants only those without a description.
class _PickyTracker implements IChangeTracker<List<Object?>> {
  @override
  List<Object?> createChangeSummary(List<Object?>? previousChangeSummary) => [];

  @override
  bool handleChange(ChangeContext context, List<Object?> changeSummary) {
    changeSummary.add(context.change);
    return context.change == null;
  }

  @override
  void beforeUpdate(IReader reader, List<Object?> changeSummary) {}
}

class _LoggingObserver implements IObserver {
  _LoggingObserver(this._name, this._log);

  final String _name;
  final List<Object?> _log;

  @override
  void beginUpdate(IObservable<Object?> observable) =>
      _log.add([_name, 'begin']);

  @override
  void endUpdate(IObservable<Object?> observable) {
    _log.add([_name, 'end']);
    observable.reportChanges();
  }

  @override
  void handlePossibleChange(IObservable<Object?> observable) =>
      _log.add([_name, 'possible change']);

  @override
  void handleChange(IObservable<Object?> observable, Object? change) =>
      _log.add([_name, 'change', change]);
}
