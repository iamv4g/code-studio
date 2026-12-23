// Upstream: src/vs/base/test/common/lifecycle.test.ts
import 'dart:async';

import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/base/common/event.dart';
import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:test/test.dart';

import 'utils.dart';

class _Disposable implements IDisposable {
  bool isDisposed = false;

  @override
  void dispose() => isDisposed = true;
}

/// Counts how often it is formatted.
class _StackTrace implements StackTrace {
  int reads = 0;

  @override
  String toString() {
    reads++;
    return 'Error\n    at allocation (test.js:1:1)';
  }
}

class _Failure(final String message) implements Exception {
  @override
  String toString() => message;
}

Matcher _throwsFailure(String message) =>
    throwsA(isA<_Failure>().having((e) => e.message, 'message', message));

Matcher _throwsFailures(List<String> messages) => throwsA(
  isA<AggregateError>().having(
    (e) => [for (final error in e.errors) (error.error as _Failure).message],
    'errors',
    messages,
  ),
);

/// Runs [body] and returns what it prints.
List<String> _printed(void Function() body) {
  final lines = <String>[];
  runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      print: (_, _, _, line) => lines.add(line),
    ),
  );
  return lines;
}

/// Writes down in which order the disposables go.
class _Log {
  final List<Object> entries = [];

  IDisposable disposable(Object name, [void Function()? onDispose]) =>
      _Repeatable(() {
        entries.add(name);
        onDispose?.call();
      });
}

/// Equal to all others of its kind.
class _Equal implements IDisposable {
  int count = 0;

  @override
  void dispose() => count++;

  @override
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  bool operator ==(Object other) => other is _Equal;

  @override
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  int get hashCode => 0;
}

/// Unlike the result of [toDisposable] it does its work every time.
class _Repeatable(final void Function() _onDispose) implements IDisposable {
  @override
  void dispose() => _onDispose();
}

class _Owner extends Disposable {
  T own<T extends IDisposable>(T o) => registerDisposable(o);
}

void main() {
  // Leaks are allowed here since we test lifecycle stuff:
  group('Lifecycle', () {
    test('dispose single disposable', () {
      final disposable = _Disposable();

      expect(disposable.isDisposed, isFalse);

      disposable.dispose();

      expect(disposable.isDisposed, isTrue);
    });

    test('dispose disposable array', () {
      final disposable = _Disposable();
      final disposable2 = _Disposable();

      expect(disposable.isDisposed, isFalse);
      expect(disposable2.isDisposed, isFalse);

      [disposable, disposable2].disposeAll();

      expect(disposable.isDisposed, isTrue);
      expect(disposable2.isDisposed, isTrue);
    });

    test('dispose disposables', () {
      final disposable = _Disposable();
      final disposable2 = _Disposable();

      expect(disposable.isDisposed, isFalse);
      expect(disposable2.isDisposed, isFalse);

      disposable.dispose();
      disposable2.dispose();

      expect(disposable.isDisposed, isTrue);
      expect(disposable2.isDisposed, isTrue);
    });

    test('dispose array should dispose all if a child throws on dispose', () {
      final disposedValues = <int>{};

      expect(
        [
          toDisposable(() => disposedValues.add(1)),
          toDisposable(() => throw _Failure('I am error')),
          toDisposable(() => disposedValues.add(3)),
        ].disposeAll,
        _throwsFailure('I am error'),
      );

      expect(disposedValues, {1, 3});
    });

    test('dispose array should rethrow composite error if multiple entries throw on dispose', () {
      final disposedValues = <int>{};

      expect(
        [
          toDisposable(() => disposedValues.add(1)),
          toDisposable(() => throw _Failure('I am error 1')),
          toDisposable(() => throw _Failure('I am error 2')),
          toDisposable(() => disposedValues.add(4)),
        ].disposeAll,
        _throwsFailures(['I am error 1', 'I am error 2']),
      );

      expect(disposedValues, {1, 4});
    });
  });

  group('DisposableTracker', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('does not format stacks while tracking, disposing, or excluding singletons', () {
      final tracker = DisposableTracker();
      final source = _StackTrace();

      final disposed = _Disposable();
      final singleton = _Disposable();
      final child = _Disposable();
      tracker.trackDisposable(disposed, source);
      tracker.trackDisposable(disposed, source);
      tracker.trackDisposable(singleton, source);
      tracker.trackDisposable(child, source);
      tracker.setParent(child, singleton);
      final initiallyTracked = tracker.getTrackedDisposables();

      disposed.dispose();
      tracker.markAsDisposed(disposed);
      tracker.markAsSingleton(singleton);

      expect(initiallyTracked, [disposed, singleton, child]);
      expect(tracker.getTrackedDisposables(), isEmpty);
      expect(tracker.computeLeakingDisposables(), isNull);
      expect(source.reads, 0);
    });

    test('formats allocation stacks when reporting leaks', () {
      final tracker = DisposableTracker();
      final source = _StackTrace();
      final disposable = _Disposable();
      tracker.trackDisposable(disposable, source);
      final readsBeforeReporting = source.reads;
      final result = tracker.computeLeakingDisposables()!;

      expect(readsBeforeReporting, 0);
      expect(source.reads, isPositive);
      expect(result.leaks.map((leak) => leak.value), [disposable]);
      expect(result.details, contains('at allocation (test.js:1:1)'));
    });

    test(
      'retains the original allocation site when tracking a disposable again',
      () {
        final tracker = DisposableTracker();
        final disposable = _Disposable();
        void originalAllocationSite() => tracker.trackDisposable(disposable);
        originalAllocationSite();
        tracker.trackDisposable(disposable);

        expect(tracker.getTrackedDisposables(), [disposable]);
        expect(
          tracker.computeLeakingDisposables()!.details,
          contains('originalAllocationSite'),
        );
      },
    );
  });

  group('DisposableStore', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('dispose should call all child disposes even if a child throws on dispose', () {
      final disposedValues = <int>{};

      final store = DisposableStore();
      store.add(toDisposable(() => disposedValues.add(1)));
      store.add(toDisposable(() => throw _Failure('I am error')));
      store.add(toDisposable(() => disposedValues.add(3)));

      expect(store.dispose, _throwsFailure('I am error'));

      expect(disposedValues, {1, 3});
    });

    test('dispose should throw composite error if multiple children throw on dispose', () {
      final disposedValues = <int>{};

      final store = DisposableStore();
      store.add(toDisposable(() => disposedValues.add(1)));
      store.add(toDisposable(() => throw _Failure('I am error 1')));
      store.add(toDisposable(() => throw _Failure('I am error 2')));
      store.add(toDisposable(() => disposedValues.add(4)));

      expect(store.dispose, _throwsFailures(['I am error 1', 'I am error 2']));

      expect(disposedValues, {1, 4});
    });

    test('delete should evict and dispose of the disposables', () {
      final disposedValues = <int>{};
      final disposables = [
        toDisposable(() => disposedValues.add(1)),
        toDisposable(() => disposedValues.add(2)),
      ];

      final store = DisposableStore();
      store.add(disposables[0]);
      store.add(disposables[1]);

      store.delete(disposables[0]);

      expect(disposedValues, {1});

      store.dispose();

      expect(disposedValues, {1, 2});
    });

    test('deleteAndLeak should evict and not dispose of the disposables', () {
      final disposedValues = <int>{};
      final disposables = [
        toDisposable(() => disposedValues.add(1)),
        toDisposable(() => disposedValues.add(2)),
      ];

      final store = DisposableStore();
      store.add(disposables[0]);
      store.add(disposables[1]);

      store.deleteAndLeak(disposables[0]);

      expect(disposedValues, isEmpty);

      store.dispose();

      expect(disposedValues, {2});

      disposables[0].dispose();
    });
  });

  group('Reference Collection', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('simple', () {
      final collection = _Collection();

      final ref1 = collection.acquire('test');
      expect(ref1.object, 4);
      expect(collection.count, 1);
      ref1.dispose();
      expect(collection.count, 0);

      final ref2 = collection.acquire('test');
      final ref3 = collection.acquire('test');
      expect(ref2.object, ref3.object);
      expect(collection.count, 1);

      final ref4 = collection.acquire('monkey');
      expect(ref4.object, 6);
      expect(collection.count, 2);

      ref2.dispose();
      expect(collection.count, 2);

      ref3.dispose();
      expect(collection.count, 1);

      ref4.dispose();
      expect(collection.count, 0);
    });
  });

  group('No Leakage Utilities', () {
    final throwsLeak = throwsA(
      isStateError.having(
        (e) => e.message,
        'message',
        contains('undisposed disposables'),
      ),
    );

    group('throwIfDisposablesAreLeaked', () {
      test('throws if an event subscription is not cleaned up', () {
        final eventEmitter = Emitter<void>();

        expect(
          () => throwIfDisposablesAreLeaked(() {
            eventEmitter.event.listen((_) {});
          }),
          throwsLeak,
        );
      });

      test('throws if a disposable is not disposed', () {
        expect(
          () => throwIfDisposablesAreLeaked(DisposableStore.new),
          throwsLeak,
        );
      });

      test('does not throw if all event subscriptions are cleaned up', () {
        final eventEmitter = Emitter<void>();
        throwIfDisposablesAreLeaked(() {
          eventEmitter.event.listen((_) {}).dispose();
        });
      });

      test('does not throw if all disposables are disposed', () {
        // This disposable is reported before the test and not tracked.
        toDisposable(() {});

        throwIfDisposablesAreLeaked(() {
          // This disposable is marked as singleton
          markAsSingleton(toDisposable(() {}));

          // These disposables are also marked as singleton
          final disposableStore = DisposableStore();
          disposableStore.add(toDisposable(() {}));
          markAsSingleton(disposableStore);

          toDisposable(() {}).dispose();
        });
      });
    });

    group('ensureNoDisposablesAreLeakedInTest', () {
      ensureNoDisposablesAreLeakedInTestSuite();

      test('Basic Test', () {
        toDisposable(() {}).dispose();
      });
    });
  });

  // The tests below are our own.

  group('disposing of several', () {
    late _Log log;
    setUp(() => log = _Log());

    test('takes the values of the collection at the start', () {
      final list = <IDisposable>[];
      list.addAll([
        log.disposable(1, () => list.removeAt(0)),
        log.disposable(2, () => list.add(log.disposable(3))),
      ]);
      list.disposeAll();
      expect(log.entries, [1, 2]);
    });

    test('keeps the stack trace of an error', () {
      final trace = StackTrace.fromString('the trace');
      final failing = _Repeatable(
        () => Error.throwWithStackTrace(_Failure('text'), trace),
      );
      (Object, StackTrace) errorOf(List<IDisposable> disposables) {
        try {
          disposables.disposeAll();
        } catch (error, stackTrace) {
          return (error, stackTrace);
        }
        fail('nothing was thrown');
      }

      final (single, stackTrace) = errorOf([failing]);
      expect('$single', 'text');
      expect('$stackTrace', contains('the trace'));

      final (several, _) = errorOf([failing, failing]);
      several as AggregateError;
      expect('${several.errors.last.stackTrace}', contains('the trace'));
      expect(several.message, 'Encountered errors while disposing of store');
      expect('$several', 'AggregateError: ${several.message}\ntext\ntext');
    });

    test('a store leaves out what was removed and reaches what was added', () {
      final store = DisposableStore();
      final second = log.disposable(2);
      final third = log.disposable(3);
      store.add(
        log.disposable(1, () {
          store.delete(second);
          store.deleteAndLeak(third);
          store.add(log.disposable(5, () => store.add(log.disposable(6))));
        }),
      );
      store.add(second);
      store.add(third);
      store.add(log.disposable(4));

      store.clear();
      expect(log.entries, [1, 2, 4, 5, 6]);

      store.clear();
      expect(log.entries, [1, 2, 4, 5, 6]);
      expect(store.isDisposed, isFalse);
    });

    test('a store disposes again of what was removed and added again', () {
      final store = DisposableStore();
      final first = log.disposable(1);
      store.add(first);
      var isFirstTime = true;
      store.add(
        log.disposable(2, () {
          if (!isFirstTime) return;
          isFirstTime = false;
          store
            ..deleteAndLeak(first)
            ..add(log.disposable(3))
            ..add(first);
        }),
      );
      store.clear();
      expect(log.entries, [1, 2, 3, 1]);
    });

    test('a map leaves out what was removed and reaches what was added', () {
      final map = DisposableMap<String, IDisposable>();
      map.set(
        'a',
        log.disposable(1, () {
          map.deleteAndDispose('b');
          map.set('d', log.disposable(4));
        }),
      );
      map.set('b', log.disposable(2));
      map.set('c', log.disposable(3));

      map.clearAndDisposeAll();
      expect(log.entries, [1, 2, 3, 4]);
      expect(map.size, 0);
    });
  });

  group('DisposableStore, more', () {
    test('disposes of a value once, in the order of the first add', () {
      final log = _Log();
      final [first, second] = [log.disposable(1), log.disposable(2)];
      final store = DisposableStore()
        ..add(first)
        ..add(second)
        ..add(first);
      store.dispose();
      store.dispose();
      expect(log.entries, [1, 2]);
      expect(store.isDisposed, isTrue);
    });

    test('warns when it has been disposed of', () {
      final store = DisposableStore();
      expect(_printed(() => store.add(_Disposable())), isEmpty);
      store.dispose();

      final late = _Disposable();
      expect(
        _printed(() => expect(store.add(late), same(late))).single,
        allOf(startsWith('Trying to add a disposable'), contains('\n')),
      );
      expect(late.isDisposed, isFalse);
      expect(_printed(() => store.add(Disposable.none)), isEmpty);
    });

    test('deletes a value that it does not have', () {
      final disposable = _Disposable();
      DisposableStore().delete(disposable);
      expect(disposable.isDisposed, isTrue);
    });

    test('cannot hold itself', () {
      final store = DisposableStore();
      expect(() => store.add(store), throwsArgumentError);
      expect(() => store.delete(store), throwsArgumentError);
      final owner = _Owner();
      expect(() => owner.own(owner), throwsArgumentError);
    });

    test('reports a use after dispose', () {
      final errors = <Object>[];
      final previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);

      final store = DisposableStore()..assertNotDisposed();
      expect(errors, isEmpty);
      store.dispose();
      store.assertNotDisposed();
      expect(errors.single, isA<BugIndicatingError>());
    });
  });

  test('Disposable disposes of what it was given', () {
    final owner = _Owner();
    final disposable = _Disposable();
    expect(owner.own(disposable), same(disposable));
    owner.dispose();
    expect(disposable.isDisposed, isTrue);
  });

  test('toDisposable calls its function once', () {
    var count = 0;
    toDisposable(() => count++)
      ..dispose()
      ..dispose();
    expect(count, 1);
  });

  test('combinedDisposable disposes of all', () {
    final log = _Log();
    combinedDisposable([log.disposable(1), log.disposable(2)]).dispose();
    expect(log.entries, [1, 2]);

    // It does not follow the list.
    final list = [log.disposable(3)];
    final combined = combinedDisposable(list);
    list.clear();
    combined.dispose();
    expect(log.entries, [1, 2, 3]);
  });

  group('MutableDisposable', () {
    test('disposes of the previous value', () {
      final log = _Log();
      final mutable = MutableDisposable<IDisposable>();
      expect(mutable.value, isNull);

      final first = log.disposable(1, () => log.entries.add(mutable.value!));
      mutable.value = first;
      mutable.value = first;
      expect(mutable.value, same(first));
      expect(log.entries, isEmpty);

      // The old value is still there while it is disposed of.
      final second = log.disposable(2);
      mutable.value = second;
      expect(log.entries, [1, first]);
      expect(mutable.value, same(second));

      mutable.clear();
      expect(log.entries, [1, first, 2]);
      expect(mutable.value, isNull);
    });

    test('takes no value after dispose', () {
      final log = _Log();
      final mutable = MutableDisposable<IDisposable>()
        ..value = log.disposable(1);
      mutable.dispose();
      mutable.dispose();
      expect(log.entries, [1]);

      mutable.value = log.disposable(2);
      expect(mutable.value, isNull);
      expect(mutable.clearAndLeak(), isNull);
      expect(log.entries, [1]);
    });

    test('gives its value away', () {
      final value = _Disposable();
      final mutable = MutableDisposable<_Disposable>()..value = value;
      expect(mutable.clearAndLeak(), same(value));
      expect(mutable.value, isNull);
      mutable.dispose();
      expect(value.isDisposed, isFalse);
    });
  });

  test('RefCountedDisposable disposes with the last release', () {
    final log = _Log();
    final counted = RefCountedDisposable(log.disposable(1))
      ..acquire()
      ..release();
    expect(log.entries, isEmpty);
    counted.release();
    expect(log.entries, [1]);
    counted.release();
    expect(log.entries, [1]);
  });

  test('ReferenceCollection uses the arguments only to create', () {
    final collection = _Texts();
    final first = collection.acquire('key', 'a');
    final second = collection.acquire('key', 'b');
    expect([first.object, second.object], ['key a', 'key a']);

    // A reference counts once.
    first.dispose();
    first.dispose();
    expect(collection.destroyed, isEmpty);
    second.dispose();
    expect(collection.destroyed, ['key: key a']);
    expect(collection.acquire('key').object, 'key null');
  });

  test('disposeOnReturn also disposes after an error', () {
    final log = _Log();
    disposeOnReturn((store) {
      store.add(log.disposable(1));
      log.entries.add('returns');
    });
    expect(log.entries, ['returns', 1]);
    expect(
      () => disposeOnReturn((store) {
        store.add(log.disposable(2));
        throw _Failure('text');
      }),
      _throwsFailure('text'),
    );
    expect(log.entries, ['returns', 1, 2]);
  });

  group('DisposableMap', () {
    test('disposes of a value that is replaced or deleted', () {
      final log = _Log();
      final map = DisposableMap<String, IDisposable>()
        ..set('a', log.disposable(1))
        ..set('a', log.disposable(2));
      expect(log.entries, [1]);
      final kept = log.disposable(3);
      map.set('a', kept, skipDisposeOnOverwrite: true);
      expect(log.entries, [1]);

      expect([map.has('a'), map.has('b'), map.size], [true, false, 1]);
      expect(map.get('a'), same(kept));
      expect(map.get('b'), isNull);
      expect(map.deleteAndLeak('a'), same(kept));
      expect(map.deleteAndLeak('a'), isNull);
      expect(log.entries, [1]);

      map.set('b', kept);
      expect(map.keys, ['b']);
      expect(map.values, [kept]);
      expect(map.entries.single.key, 'b');
      map.deleteAndDispose('b');
      map.deleteAndDispose('b');
      expect(log.entries, [1, 3]);
      expect(map.size, 0);
    });

    test('warns after dispose, but keeps the value', () {
      final log = _Log();
      final map = DisposableMap<String, IDisposable>();
      expect(_printed(() => map.set('a', log.disposable(1))), isEmpty);
      map.dispose();
      expect(log.entries, [1]);
      expect(
        _printed(() => map.set('a', log.disposable(2))).single,
        startsWith('Trying to add a disposable to a DisposableMap'),
      );
      expect(map.size, 1);
    });

    test('compares keys with == or by identity', () {
      final [a, b] = [_Equal(), _Equal()];
      final byValue = DisposableMap<_Equal, IDisposable>()
        ..set(a, _Disposable())
        ..set(b, _Disposable());
      expect(byValue.size, 1);
      final byIdentity = DisposableMap<_Equal, IDisposable>.identity()
        ..set(a, _Disposable())
        ..set(b, _Disposable());
      expect(byIdentity.size, 2);
    });
  });

  test('disposables are told apart by identity', () {
    final tracker = DisposableTracker();
    final [a, b] = [_Equal(), _Equal()];
    final store = DisposableStore()
      ..add(a)
      ..add(b);
    final mutable = MutableDisposable<_Equal>()..value = a;
    tracker
      ..trackDisposable(a)
      ..trackDisposable(b);
    expect(tracker.getTrackedDisposables(), [same(a), same(b)]);

    mutable.value = b;
    expect([a.count, b.count], [1, 0]);
    expect(mutable.value, same(b));
    store.dispose();
    expect([a.count, b.count], [2, 1]);
  });

  test('a disposable that disposes of itself does so once', () {
    var count = 0;
    late final IDisposable disposable;
    disposable = toDisposable(() {
      count++;
      disposable.dispose();
    });
    disposable.dispose();
    expect(count, 1);

    // The object is still there while it is destroyed, so that it can be
    // acquired again.
    late final IReference<String> reference;
    late final _Texts collection;
    IReference<String>? again;
    collection = _Texts(
      onDestroy: () {
        again = collection.acquire('key');
        reference.dispose();
      },
    );
    reference = collection.acquire('key');
    reference.dispose();
    expect(collection.destroyed, ['key: key null']);
    expect(again!.object, same(reference.object));
  });

  group('the tracker knows the parent of', () {
    late DisposableTracker tracker;
    setUp(() => setDisposableTracker(tracker = DisposableTracker()));
    tearDown(() => setDisposableTracker(null));

    /// The leaks, without those that belong to another one.
    List<IDisposable> leaks() => [
      for (final info
          in tracker.computeLeakingDisposables()?.leaks ??
              const <DisposableInfo>[])
        info.value,
    ];

    test('a value in a store', () {
      final value = toDisposable(() {});
      final store = DisposableStore()..add(value);
      expect(leaks(), [store]);
      store.deleteAndLeak(value);
      expect(leaks(), [value, store]);
      store.add(value);
      store.dispose();
      expect(leaks(), isEmpty);
    });

    test('nothing, when it is disposed of although a child throws', () {
      final owner = _Owner();
      owner.own(toDisposable(() => throw StateError('child')));
      expect(owner.dispose, throwsStateError);
      expect(leaks(), isEmpty);
    });

    test('a value that comes too late', () {
      final store = DisposableStore()..dispose();
      final value = toDisposable(() {});
      _printed(() => store.add(value));
      markAsSingleton(store);
      expect(leaks(), isEmpty);
    });

    test('a value of a disposable', () {
      final owner = _Owner()..own(toDisposable(() {}));
      expect(leaks(), [owner]);
      owner.dispose();
      expect(leaks(), isEmpty);
    });

    test('combined values', () {
      final combined = combinedDisposable([toDisposable(() {})]);
      expect(leaks(), [combined]);
      combined.dispose();
      expect(leaks(), isEmpty);
    });

    test('a value that can change', () {
      final value = toDisposable(() {});
      final mutable = MutableDisposable<IDisposable>()..value = value;
      expect(leaks(), [mutable]);
      mutable.clearAndLeak();
      expect(leaks(), [value, mutable]);
      mutable.value = value;
      mutable.dispose();
      expect(leaks(), isEmpty);
    });

    test('a value in a map', () {
      final value = toDisposable(() {});
      final map = DisposableMap<int, IDisposable>()..set(1, value);
      expect(leaks(), [map]);
      map.deleteAndLeak(1);
      expect(leaks(), [value, map]);
      map.set(1, value);
      map.dispose();
      expect(leaks(), isEmpty);
    });

    test('nothing, when it was made before', () {
      setDisposableTracker(null);
      final store = DisposableStore();
      setDisposableTracker(tracker);
      final value = store.add(toDisposable(() {}));
      // Only what has a stack trace can leak.
      expect(leaks(), [value]);
      markAsSingleton(store);
      expect(leaks(), isEmpty);
    });
  });

  test('a report describes ten leaks, unless told otherwise', () {
    final tracker = DisposableTracker();
    for (var i = 0; i < 11; i++) {
      tracker.trackDisposable(_Disposable());
    }
    final (:leaks, :details) = tracker.computeLeakingDisposables()!;
    expect(leaks, hasLength(11));
    expect(details, contains('Leaking disposable 10/11'));
    expect(details, isNot(contains('Leaking disposable 11/11')));
    expect(details, contains('... and 1 more leaking disposables'));
  });

  test('a report starts where the disposable was made', () {
    final tracker = DisposableTracker();
    setDisposableTracker(tracker);
    addTearDown(() => setDisposableTracker(null));
    toDisposable(() {});
    final details = tracker.computeLeakingDisposables()!.details;
    expect(details, isNot(contains(RegExp(r'at (\w+\.)*trackDisposable'))));
    expect(details, contains('FunctionDisposable'));
  });
}

class _Collection extends ReferenceCollection<int, Never> {
  int count = 0;

  @override
  int createReferencedObject(String key, _) {
    count++;
    return key.length;
  }

  @override
  void destroyReferencedObject(String key, int object) => count--;
}

class _Texts({final void Function()? _onDestroy})
    extends ReferenceCollection<String, String> {
  final List<String> destroyed = [];

  @override
  String createReferencedObject(String key, String? arguments) =>
      '$key $arguments';

  @override
  void destroyReferencedObject(String key, String object) {
    destroyed.add('$key: $object');
    _onDestroy?.call();
  }
}
