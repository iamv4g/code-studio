import 'dart:async';

import 'package:donaco/donaco.dart';

import '../scenario.dart';

/// Covers `lifecycle.ts`: a sequence of operations on one object of each kind,
/// and the report of a tracker.
///
/// The result is what happened in which order. What is disposed of may change
/// the store and the map meanwhile, or throw.
class LifecycleScenario extends Scenario {
  const LifecycleScenario();

  @override
  String get name => 'lifecycle';

  @override
  Object? generate(Rng rng) => {
    // What the disposables do.
    'kinds': [for (var i = 0; i < 8; i++) rng.below(8)],
    'operations': [
      for (var i = rng.below(20); i > 0; i--)
        [rng.below(26), rng.below(8), rng.below(8)],
    ],
    'tracker': _generateTracker(rng),
  };

  static Map<String, Object?> _generateTracker(Rng rng) => {
    'stacks': [
      for (var i = 0; i < 4; i++)
        [
          const ['Error', ''][rng.below(2)],
          for (var i = rng.below(3); i > 0; i--)
            const [
              '    at trackDisposable (life.js:1:1)',
              '    at DisposableTracker.trackDisposable (life.js:2:2)',
            ][rng.below(2)],
          for (var i = 1 + rng.below(4); i > 0; i--)
            '    at ${const ['a', 'b', 'c'][rng.below(3)]} (test.js:$i:1)',
        ].join('\n'),
    ],
    'operations': [
      for (var i = rng.below(12); i > 0; i--)
        [rng.below(8), rng.below(6), rng.below(6)],
    ],
    'maxReported': 1 + rng.below(4),
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final log = <Object?>[];
    runZoned(
      () => _Run(
        log,
        (input['kinds']! as List<Object?>).cast(),
      ).run((input['operations']! as List<Object?>).cast<List<Object?>>()),
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => log.add(line.split('\n').first),
      ),
    );
    return [log, _runTracker(input['tracker']! as Map<String, Object?>)];
  }

  static Object? _runTracker(Map<String, Object?> input) {
    final tracker = DisposableTracker();
    final stacks = (input['stacks']! as List<Object?>).cast<String>();
    final disposables = [for (var i = 0; i < 6; i++) _Tracked(i)];
    for (final operation in input['operations']! as List<Object?>) {
      final [action, i, j] = (operation! as List<Object?>).cast<int>();
      switch (action) {
        case 0 || 1 || 2 || 3:
          tracker.trackDisposable(
            disposables[i],
            StackTrace.fromString(stacks[j % stacks.length]),
          );
        case 4 || 5:
          // A parent has a larger number, so that there is no cycle.
          tracker.setParent(disposables[i], i < j ? disposables[j] : null);
        case 6:
          tracker.markAsDisposed(disposables[i]);
        case _:
          tracker.markAsSingleton(disposables[i]);
      }
    }
    final result = tracker.computeLeakingDisposables(
      maxReported: input['maxReported']! as int,
    );
    return [
      [for (final d in tracker.getTrackedDisposables()) (d as _Tracked).id],
      if (result case (:final leaks, :final details)) ...[
        [for (final leak in leaks) (leak.value as _Tracked).id],
        details.replaceAll('_Tracked', 'Tracked'),
      ],
    ];
  }
}

class _Tracked(final int id) implements IDisposable {
  @override
  void dispose() {}
}

class _Item(final int id, final void Function() _onDispose)
    implements IDisposable {
  @override
  void dispose() => _onDispose();
}

class _Owner extends Disposable {
  void own(IDisposable o) => registerDisposable(o);
}

class _Collection(final List<Object?> _log)
    extends ReferenceCollection<String, int> {
  @override
  String createReferencedObject(String key, int? arguments) {
    _log.add('create $key');
    return '$key-${arguments ?? 'none'}';
  }

  @override
  void destroyReferencedObject(String key, String object) =>
      _log.add('destroy $key $object');
}

class _Run(final List<Object?> _log, final List<int> _kinds) {
  final _store = DisposableStore();
  final _map = DisposableMap<int, _Item>();
  final _mutable = MutableDisposable<_Item>();
  final _owner = _Owner();
  late final _collection = _Collection(_log);
  final _references = <IReference<String>>[];
  late final _items = [for (var i = 0; i < _kinds.length; i++) _create(i)];
  late final _counted = RefCountedDisposable(_items[0]);
  int _depth = 0;
  int _changes = 0;

  _Item _create(int id) => _Item(id, () {
    _log.add('dispose $id');
    // Disposables that dispose of each other would never end.
    if (_depth > 3 || _changes++ > 30) return;
    _depth++;
    final next = _items[(id + 1) % _items.length];
    final other = _items[(id + 3) % _items.length];
    try {
      switch (_kinds[id]) {
        case 0:
          throw StateError('error $id');
        case 1:
          _store.delete(other);
        case 2:
          _store.add(other);
        case 3:
          _store.deleteAndLeak(other);
          _map.deleteAndLeak(other.id);
        case 4:
          _map.set(other.id, other);
        case 5:
          _store.deleteAndLeak(next);
          _store.add(other);
          _store.add(next);
        case 6:
          _map.deleteAndLeak(next.id);
          _map.set(other.id, other, skipDisposeOnOverwrite: true);
          _map.set(next.id, next);
      }
    } finally {
      _depth--;
    }
  });

  void run(List<List<Object?>> operations) {
    for (final operation in operations) {
      final [action, i, j] = operation.cast<int>();
      try {
        _log.add(_apply(action, i, j));
      } on AggregateError catch (error) {
        _log.add([
          error.message,
          for (final error in error.errors) _describe(error.error),
        ]);
      } on Error catch (error) {
        _log.add(_describe(error));
      }
    }
    _log.add([_store.isDisposed, _map.size, _mutable.value?.id]);
  }

  static String _describe(Object error) => switch (error) {
    StateError(:final message) => message,
    ArgumentError(:final message) => '$message',
    AggregateError(:final message) => message,
    _ => throw error,
  };

  Object? _apply(int action, int i, int j) {
    final item = _items[i];
    switch (action) {
      case 0 || 1 || 2:
        return identical(_store.add(item), item);
      case 3:
        _store.delete(item);
      case 4:
        _store.deleteAndLeak(item);
      case 5:
        _store.clear();
      case 6:
        if (i < 2) _store.dispose();
      case 7:
        if (i < 4) _store.add(_store);
        _store.delete(_store);
      case 8 || 9:
        _map.set(i, item, skipDisposeOnOverwrite: j < 4);
      case 10:
        _map.set(i, _items[j]);
      case 11:
        _map.deleteAndDispose(i);
      case 12:
        return _map.deleteAndLeak(i)?.id;
      case 13:
        _map.clearAndDisposeAll();
      case 14:
        if (i < 2) _map.dispose();
      case 15:
        return [
          _map.has(i),
          _map.get(i)?.id,
          [..._map.keys],
          [for (final value in _map.values) value.id],
          [for (final entry in _map.entries) entry.key],
        ];
      case 16 || 17:
        _mutable.value = item;
        return _mutable.value?.id;
      case 18:
        _mutable.clear();
      case 19:
        return _mutable.clearAndLeak()?.id;
      case 20:
        if (i < 2) _mutable.dispose();
      case 21:
        if (i < 6) {
          _owner.own(i == 0 ? _owner : _items[j]);
        } else {
          _owner.dispose();
        }
      case 22:
        i < 3 ? _counted.acquire() : _counted.release();
      case 23:
        final reference = _collection.acquire('key ${i % 2}', j < 4 ? j : null);
        _references.add(reference);
        return reference.object;
      case 24:
        if (i < _references.length) _references[i].dispose();
      case _:
        final combined = combinedDisposable([item, _items[j]]);
        combined.dispose();
        combined.dispose();
        [item, _items[j]].disposeAll();
        Disposable.none.dispose();
        disposeOnReturn((store) => store.add(item));
    }
    return null;
  }
}
