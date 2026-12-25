import 'package:donaco/src/base/common/cancellation.dart';
import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/base/common/event.dart';
import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:donaco/src/base/common/observable.dart';
import 'package:donaco/src/base/common/observable_internal/observables/derived_impl.dart';
import 'package:donaco/src/base/common/observable_internal/transaction.dart';
import 'package:test/test.dart';

import '../utils.dart';
import 'utils.dart';

void main() {
  final ds = ensureNoDisposablesAreLeakedInTestSuite();
  late Log log;

  setUp(() {
    log = Log();
    final previous = errorHandler.unexpectedErrorHandler;
    addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
    errorHandler.unexpectedErrorHandler = (e, _) => log.log('error: $e');
  });

  final isBug = isA<BugIndicatingError>();

  group('a derived whose computation throws', () {
    late ObservableValue<int> source;

    setUp(() => source = ObservableValue(-1));

    /// Throws for a negative [source].
    T compute<T>(IReader reader, T Function(int value) result) {
      final value = source.read(reader);
      log.log('compute $value');
      return value < 0 ? throw 'negative' : result(value);
    }

    test('throws the same error again without a new computation', () {
      final d = derived((reader) => compute(reader, (value) => value));
      ds.add(keepObserved(d));

      expect(d.get, throwsA('negative'));
      expect(log.getAndClearEntries(), ['compute -1', 'error: negative']);
      expect(d.get, throwsA('negative'));
      expect(log.getAndClearEntries(), isEmpty);

      source.set(-2, null);
      expect(d.get, throwsA('negative'));
      expect(log.getAndClearEntries(), ['compute -2', 'error: negative']);

      source.set(3, null);
      expect(d.get(), 3);
      expect(log.getAndClearEntries(), ['compute 3']);
    });

    test('gives null if that is a value of its type', () {
      final d = derived<int?>((reader) => compute(reader, (value) => value));
      ds.add(keepObserved(d));

      expect([d.get(), d.get()], [null, null]);
      expect(log.getAndClearEntries(), ['compute -1', 'error: negative']);
    });

    test('keeps an earlier value and does not tell the observers', () {
      final d = derived((reader) => compute(reader, (value) => value));
      source.set(1, null);
      ds.add(autorun((reader) => log.log('run ${d.read(reader)}')));
      expect(log.getAndClearEntries(), ['compute 1', 'run 1']);

      source.set(-1, null);
      expect(log.getAndClearEntries(), ['compute -1', 'error: negative']);
      expect(d.get(), 1);
      expect(log.getAndClearEntries(), isEmpty);

      source.set(1, null);
      expect(log.getAndClearEntries(), ['compute 1']);
      source.set(2, null);
      expect(log.getAndClearEntries(), ['compute 2', 'run 2']);
    });

    test('the first value after the error is a change', () {
      final d = derived(
        (reader) => compute(reader, (value) => value),
        equals: (a, b) {
          log.log('equals $a $b');
          return true;
        },
      );
      ds.add(autorun((reader) => log.log('run ${d.read(reader)}')));
      expect(log.getAndClearEntries(), [
        'compute -1',
        'error: negative',
        'error: negative',
      ]);

      source.set(1, null);
      expect(log.getAndClearEntries(), ['compute 1', 'run 1']);
      source.set(2, null);
      expect(log.getAndClearEntries(), ['compute 2', 'equals 1 2']);
    });

    test('equals gets null after an error if that is a value', () {
      final d = derived<int?>(
        (reader) => compute(reader, (value) => value),
        equals: (a, b) {
          log.log('equals $a $b');
          return a == b;
        },
      );
      ds.add(autorun((reader) => log.log('run ${d.read(reader)}')));
      expect(log.getAndClearEntries(), [
        'compute -1',
        'error: negative',
        'run null',
      ]);

      source.set(1, null);
      expect(log.getAndClearEntries(), ['compute 1', 'equals null 1', 'run 1']);
    });

    test('a derived that reads it is computed again when it is over', () {
      final inner = derived((reader) => compute(reader, (value) => value));
      final outer = derived((reader) => inner.read(reader) * 2);
      ds.add(autorun((reader) => log.log('run ${outer.read(reader)}')));
      expect(log.getAndClearEntries(), [
        'compute -1',
        // One report of each that could not go on
        'error: negative',
        'error: negative',
        'error: negative',
      ]);

      source.set(4, null);
      expect(log.getAndClearEntries(), ['compute 4', 'run 8']);
    });

    test('without observers leaves nothing behind', () {
      final logged = LoggingObservableValue('source', -1, log);
      final inner = derived((reader) {
        reader.store.add(toDisposable(() => log.log('disposed')));
        return logged.read(reader) < 0 ? throw 'negative' : 1;
      });
      final outer = derived((reader) => inner.read(reader));

      expect(inner.get, throwsA('negative'));
      expect(log.getAndClearEntries(), [
        'source.firstObserverAdded',
        'source.get',
        'source.lastObserverRemoved',
        'disposed',
      ]);
      expect(outer.get, throwsA('negative'));
      expect(log.getAndClearEntries(), [
        'source.firstObserverAdded',
        'source.get',
        'error: negative',
        'source.lastObserverRemoved',
        'disposed',
      ]);
    });

    test('is reported to recomputeInitiallyAndOnChange', () {
      final d = derived((reader) => compute(reader, (value) => value));
      final store = ds.add(DisposableStore());
      expect(
        d.recomputeInitiallyAndOnChange(store, (v) => log.log('value $v')),
        same(d),
      );
      expect(log.getAndClearEntries(), [
        'compute -1',
        'error: negative',
        'error: negative',
      ]);
      source.set(1, null);
      expect(log.getAndClearEntries(), ['compute 1', 'value 1']);

      store.clear();
      source.set(2, null);
      expect(log.getAndClearEntries(), isEmpty);
    });

    test('is reported when the reaction ends in the same transaction', () {
      source.set(1, null);
      final d = derived((reader) => compute(reader, (value) => value));
      final store = ds.add(DisposableStore());
      d.recomputeInitiallyAndOnChange(store, (v) => log.log('value $v'));
      ds.add(autorun((reader) => log.log('run ${source.read(reader)}')));
      log.getAndClearEntries();
      transaction((tx) {
        source.set(-1, tx);
        store.clear();
      });
      expect(log.getAndClearEntries(), [
        'compute -1',
        'error: negative',
        'run -1',
      ]);
    });

    for (final (name, handleValue) in [
      ('with', (int value) => log.log('value $value')),
      ('without', null),
    ]) {
      test('lets the others run again after that, $name a function', () {
        source.set(1, null);
        final d = derived((reader) => compute(reader, (value) => value));
        final store = ds.add(DisposableStore());
        d.recomputeInitiallyAndOnChange(store, handleValue);
        ds.add(autorun((reader) => log.log('run ${source.read(reader)}')));
        log.getAndClearEntries();
        transaction((tx) {
          source.set(-1, tx);
          store.clear();
        });
        expect(log.getAndClearEntries(), [
          'compute -1',
          'error: negative',
          'run -1',
        ]);
        source.set(2, null);
        expect(log.getAndClearEntries(), ['run 2']);
      });
    }

    // Upstream lets the error out of the transaction. The last autorun then
    // stays in the update and never runs again.
    test(
      'is reported when it failed because it was computed within itself',
      () {
        final other = ObservableValue(0);
        final d = derived((reader) {
          final value = source.read(reader);
          if (value == 1) {
            other.set(1, null);
          }
          return value + other.read(reader);
        });
        final store = ds.add(DisposableStore());
        d.recomputeInitiallyAndOnChange(store, (v) => log.log('value $v'));
        ds
          ..add(
            autorun((reader) {
              other.read(reader);
              log.log('run ${d.get()}');
            }),
          )
          ..add(autorun((reader) => log.log('source ${source.read(reader)}')));
        expect(log.getAndClearEntries(), ['value -1', 'run -1', 'source -1']);
        transaction((tx) {
          source.set(1, tx);
          store.clear();
        });
        expect(log.getAndClearEntries(), [
          'run 2',
          'error: BugIndicatingError: The reader object cannot be used outside '
              'its compute function!',
          'source 1',
        ]);
        source.set(2, null);
        other.set(3, null);
        expect(log.getAndClearEntries(), ['source 2', 'run 5']);
      },
    );

    test('is reported once by recomputeInitiallyAndOnChange alone', () {
      derived((reader) => compute(reader, (value) => value))
          .recomputeInitiallyAndOnChange(ds.add(DisposableStore()));
      expect(log.getAndClearEntries(), ['compute -1', 'error: negative']);
      source.set(1, null);
      expect(log.getAndClearEntries(), ['compute 1']);
    });

    test('is left out by runOnChange', () {
      final d = derived((reader) => compute(reader, (value) => value));
      ds.add(
        runOnChange<int, Never>(d, (value, previous, deltas) {
          log.log('$previous to $value, $deltas');
        }),
      );
      log.getAndClearEntries();
      source.set(1, null);
      expect(log.getAndClearEntries(), ['compute 1']);
      source.set(2, null);
      expect(log.getAndClearEntries(), ['compute 2', '1 to 2, []']);
    });
  });

  group('a change tracker that throws', () {
    test('in beforeUpdate', () {
      final source = ObservableValue(0);
      final tracker = _Tracker(source, log);
      final d = derivedHandleChanges<int, List<int>, Never>(
        (reader, changes) => source.read(reader),
        changeTracker: tracker,
      );
      tracker.beforeUpdateError = 'before';
      ds.add(keepObserved(d));
      expect(d.get, throwsA('before'));
      expect(log.getAndClearEntries(), ['error: before']);

      // Nothing was read, so that nothing tells of a change.
      tracker.beforeUpdateError = null;
      source.set(1, null);
      expect(d.get, throwsA('before'));
    });

    group('in beforeUpdate, with values that were read before', () {
      late LoggingObservableValue<int> tracked;
      late LoggingObservableValue<int> read;
      late _ReadingTracker tracker;

      setUp(() {
        tracked = LoggingObservableValue('tracked', 0, log);
        read = LoggingObservableValue('read', 0, log);
        tracker = _ReadingTracker(tracked);
      });

      List<String> entries() => [
        for (final entry in log.getAndClearEntries())
          if (!entry.contains('.get') && !entry.contains('.set')) entry,
      ];

      test('a derived', () {
        final d = derivedHandleChanges<int, List<String>, Never>((
          reader,
          changes,
        ) {
          log.log('compute after $changes');
          return tracked.read(reader) + read.read(reader);
        }, changeTracker: tracker);
        final kept = keepObserved(d);
        expect(d.get(), 0);
        expect(entries(), [
          'tracked.firstObserverAdded',
          'compute after []',
          'read.firstObserverAdded',
        ]);

        // The earlier value stays, and the error is reported once.
        tracker.error = 'before';
        read.set(1, null);
        expect([d.get(), d.get()], [0, 0]);
        expect(entries(), ['error: before']);
        expect(
          () => tracker.lastReader.readObservable(tracked),
          throwsA(isBug),
        );

        // Not read before the error, but known from the last value
        read.set(2, null);
        expect(d.get(), 0);
        expect(entries(), ['error: before']);
        // Read before the error
        tracked.set(10, null);
        expect(d.get(), 0);
        expect(entries(), ['error: before']);

        // The next try has all changes since the last value.
        tracker.error = null;
        read.set(3, null);
        expect(d.get(), 13);
        expect(entries(), ['compute after [read, read, tracked, read]']);
        read.set(4, null);
        expect(d.get(), 14);
        expect(entries(), ['compute after [read]']);

        kept.dispose();
        expect(entries(), [
          'tracked.lastObserverRemoved',
          'read.lastObserverRemoved',
        ]);
      });

      test('a derived with a dependency that has not told its change', () {
        final source = ObservableValue(0);
        final other = derived((reader) => source.read(reader));
        final d = derivedHandleChanges<String, List<String>, Never>(
          (reader, _) => '${tracked.read(reader)} ${other.read(reader)}',
          changeTracker: tracker,
        );
        ds.add(autorun((reader) => log.log('run ${d.read(reader)}')));
        expect(entries().last, 'run 0 0');
        tracker.error = 'before';
        transaction((tx) {
          source.set(1, tx);
          tracked.set(1, tx);
        });
        expect(entries().toSet(), {'error: before'});
        tracker.error = null;
        source.set(2, null);
        expect(entries(), ['run 1 2']);
      });

      test('a derived that is computed meanwhile and changes again', () {
        final source = ObservableValue(0);
        late final IObservable<int> d;
        var isFirst = false;
        d = derivedHandleChanges<int, Null, Never>(
          (reader, _) => source.read(reader),
          changeTracker: _FunctionTracker(() {
            if (isFirst) {
              isFirst = false;
              expect(d.get(), 1);
              source.set(2, null);
              throw 'before';
            }
          }),
        );
        ds.add(keepObserved(d));
        expect(d.get(), 0);
        isFirst = true;
        source.set(1, null);
        // The other computation decides that there is one more, as upstream.
        expect(d.get(), 2);
        expect(log.getAndClearEntries(), ['error: before']);
      });

      test('a change made for the next summary is not in this one', () {
        final source = ObservableValueWithChange<int, String>(0);
        final d = derivedHandleChanges<int, List<Object?>, Never>(
          (reader, changes) {
            log.log('$changes');
            return source.read(reader);
          },
          changeTracker: _SummaryTracker(() {
            if (source.get() == 1) {
              source.set(2, null, 'two');
            }
          }),
        );
        ds.add(keepObserved(d));
        d.get();
        source.set(1, null, 'one');
        expect(d.get(), 2);
        expect(log.getAndClearEntries(), ['[]', '[one]']);
      });

      test('a derived whose tracker cannot make a summary', () {
        final d = derivedHandleChanges<int, List<String>, Never>(
          (reader, _) => read.read(reader),
          changeTracker: tracker,
        );
        ds.add(keepObserved(d));
        d.get();
        tracker.summaryError = 'summary';
        read.set(1, null);
        entries();
        expect(d.get(), 0);
        expect(entries(), ['error: summary']);
        tracker.summaryError = null;
        read.set(2, null);
        expect(d.get(), 2);
      });

      test('a derived that loses its last observer after the error', () {
        final d = derivedHandleChanges<int, List<String>, Never>(
          (reader, _) => read.read(reader),
          changeTracker: tracker,
        );
        final kept = keepObserved(d);
        d.get();
        tracker.error = 'before';
        read.set(1, null);
        d.get();
        entries();
        kept.dispose();
        expect(entries(), [
          'tracked.lastObserverRemoved',
          'read.lastObserverRemoved',
        ]);
      });

      test('an autorun', () {
        final run = autorunHandleChanges<List<String>>((reader, changes) {
          log.log('run ${read.read(reader)} after $changes');
        }, changeTracker: tracker);
        expect(entries().last, 'run 0 after []');

        tracker.error = 'before';
        read.set(1, null);
        // As upstream it keeps only what it has read before the error.
        expect(entries(), ['error: before', 'read.lastObserverRemoved']);
        expect(
          () => tracker.lastReader.readObservable(tracked),
          throwsA(isBug),
        );
        read.set(2, null);
        expect(entries(), isEmpty);
        tracked.set(1, null);
        expect(entries(), ['error: before']);

        tracker.error = null;
        tracked.set(2, null);
        expect(entries(), [
          'read.firstObserverAdded',
          'run 2 after [read, tracked, tracked]',
        ]);
        run.dispose();
        expect(entries(), [
          'tracked.lastObserverRemoved',
          'read.lastObserverRemoved',
        ]);
      });
    });

    test('in handleChange', () {
      final source = ObservableValue(0);
      final tracker = _Tracker(source, log);
      final d = derivedHandleChanges<int, List<int>, Never>(
        (reader, changes) => source.read(reader),
        changeTracker: tracker,
      );
      ds
        ..add(autorun((reader) => log.log('run ${d.read(reader)}')))
        ..add(
          autorunHandleChanges(
            (reader, changes) => log.log('own run ${source.read(reader)}'),
            changeTracker: tracker,
          ),
        );
      expect(log.getAndClearEntries(), ['run 0', 'own run 0']);
      tracker.handleChangeError = 'handle';
      source.set(1, null);
      expect(log.getAndClearEntries(), ['error: handle', 'error: handle']);
      tracker.handleChangeError = null;
      source.set(2, null);
      expect(log.getAndClearEntries(), ['run 2', 'own run 2']);
    });

    test('a change that does not matter', () {
      final source = ObservableValue(0);
      final tracker = _Tracker(source, log)..isRelevant = false;
      final d = derivedHandleChanges<int, List<int>, Never>(
        (reader, changes) => source.read(reader),
        changeTracker: tracker,
      );
      ds
        ..add(autorun((reader) => log.log('run ${d.read(reader)}')))
        ..add(
          autorunHandleChanges(
            (reader, changes) => log.log('own run ${source.read(reader)}'),
            changeTracker: tracker,
          ),
        );
      log.getAndClearEntries();
      source.set(1, null);
      expect(log.getAndClearEntries(), isEmpty);
    });
  });

  group('values', () {
    test('equal values are no change', () {
      final byIdentity = ObservableValue([1]);
      final byLength = ObservableValue([
        1,
      ], equals: (a, b) => a.length == b.length);
      ds
        ..add(autorun((r) => log.log('identity ${byIdentity.read(r)}')))
        ..add(autorun((r) => log.log('length ${byLength.read(r)}')));
      log.getAndClearEntries();
      byIdentity.set(byIdentity.get(), null);
      byLength.set([2], null);
      expect(log.getAndClearEntries(), isEmpty);
      expect(byLength.get(), [1]);
      byIdentity.set([1], null);
      byLength.set([2, 3], null);
      expect(log.getAndClearEntries(), ['identity [1]', 'length [2, 3]']);
    });

    test('NaN always is a change', () {
      final value = ObservableValue(double.nan);
      ds.add(autorun((reader) => log.log('${value.read(reader)}')));
      value.set(double.nan, null);
      expect(log.getAndClearEntries(), ['NaN', 'NaN']);
    });

    test('names', () {
      final value = ObservableValue(1);
      const event = Event.none;
      expect('$value', 'ObservableValue: 1');
      expect('${ObservableValue(2, debugName: 'a')}', 'a: 2');
      expect('${ObservableSignal<int>()}', 'Observable Signal');
      expect('${ObservableSignal<int>(debugName: 'b')}', 'b');
      expect(ConstObservable(3).debugName, 'Const: 3');
      expect('${derived((_) => 1)}', 'LazyDerived<(anonymous)>');
      expect(derived((_) => 1, debugName: 'c').debugName, 'c');
      expect(value.map((v, _) => v).debugName, 'ObservableValue (mapped)');
      expect(value.map((v, _) => v, debugName: 'd').debugName, 'd');
      expect(observableFromEvent(event, (_) => 1).debugName, 'From Event');
      expect(
        observableFromEvent(event, (_) => 1, debugName: 'e').debugName,
        'From Event: e',
      );
      expect(
        observableSignalFromEvent(event).debugName,
        'Observable Signal From Event',
      );
      expect(observableSignalFromEvent(event, debugName: 'f').debugName, 'f');
      expect('${ds.add(autorun((_) {}))}', 'Autorun<(anonymous)>');
      expect('${ds.add(autorun((_) {}, debugName: 'g'))}', 'Autorun<g>');
    });

    test('a constant can be read by an autorun', () {
      final constant = ConstObservable(5);
      final d = constant.map((value, reader) => value + constant.read(reader));
      ds.add(autorun((reader) => log.log('${d.read(reader)}')));
      expect(log.getAndClearEntries(), ['10']);
      expect(constant.read(null), 5);
    });

    test('flatten follows the outer and the inner value', () {
      final a = ObservableValue(1);
      final b = ObservableValue(10);
      final outer = ObservableValue<IObservable<int>>(a, debugName: 'outer');
      final flat = outer.flatten();
      expect(flat.debugName, 'outer (flattened)');
      ds.add(autorun((reader) => log.log('${flat.read(reader)}')));
      a.set(2, null);
      b.set(20, null);
      outer.set(b, null);
      a.set(3, null);
      b.set(30, null);
      expect(log.getAndClearEntries(), ['1', '2', '20', '30']);
    });

    test('map can read other observables', () {
      final a = ObservableValue(1);
      final b = ObservableValue(10);
      final sum = a.map((value, reader) => value + b.read(reader));
      ds.add(autorun((reader) => log.log('${sum.read(reader)}')));
      a.set(2, null);
      b.set(20, null);
      expect(log.getAndClearEntries(), ['11', '12', '22']);
    });

    test('keepObserved keeps the value until the store is disposed of', () {
      final store = ds.add(DisposableStore());
      final d = derived((_) {
        log.log('compute');
        return 1;
      });
      expect(d.keepObserved(store), same(d));
      expect(log.getAndClearEntries(), isEmpty);
      d
        ..get()
        ..get();
      expect(log.getAndClearEntries(), ['compute']);
      store.dispose();
      d.get();
      expect(log.getAndClearEntries(), ['compute']);
    });
  });

  group('events', () {
    test('a value from an event', () {
      final emitter = ds.add(Emitter<int>());
      final value = observableFromEvent(emitter.event, (args) {
        log.log('compute $args');
        return (args ?? 0) ~/ 10;
      });
      expect(value.get(), 0);
      expect(emitter.hasListeners, isFalse);
      final run = autorun((reader) => log.log('run ${value.read(reader)}'));
      expect(log.getAndClearEntries(), [
        'compute null',
        'compute null',
        'run 0',
      ]);
      emitter
        ..fire(5)
        ..fire(25);
      expect(log.getAndClearEntries(), ['compute 5', 'compute 25', 'run 2']);
      run.dispose();
      expect(emitter.hasListeners, isFalse);
    });

    test('a value from an event with its own equals', () {
      final emitter = ds.add(Emitter<int>());
      final value = observableFromEvent(
        emitter.event,
        (args) => args ?? 0,
        equals: (a, b) => a.isEven == b.isEven,
      );
      ds.add(autorun((reader) => log.log('run ${value.read(reader)}')));
      emitter
        ..fire(2)
        ..fire(3)
        ..fire(5);
      expect(log.getAndClearEntries(), ['run 0', 'run 3']);
    });

    test('an event before the first read changes nothing', () {
      final emitter = ds.add(Emitter<int>());
      final value = observableFromEvent(emitter.event, (args) => args ?? 0);
      final observer = _Observer(log);
      value.addObserver(observer);
      emitter.fire(1);
      expect(log.getAndClearEntries(), isEmpty);
      expect(value.get(), 1);
      emitter.fire(2);
      expect(log.getAndClearEntries(), ['begin', 'change null', 'end']);
      value.removeObserver(observer);
    });

    test('a value from an event that cannot be computed at first', () {
      final emitter = ds.add(Emitter<int>());
      var current = -1;
      final value = observableFromEvent(
        emitter.event,
        (_) => current < 0 ? throw 'negative' : current,
      );
      final d = derived((reader) => value.read(reader));
      final run = autorun((reader) => log.log('run ${d.read(reader)}'));
      expect(log.getAndClearEntries(), ['error: negative', 'error: negative']);
      current = 1;
      emitter.fire(0);
      expect(log.getAndClearEntries(), ['run 1']);
      // It keeps the value when a later one cannot be computed.
      current = -1;
      emitter.fire(0);
      expect(d.get(), 1);
      log.getAndClearEntries();
      current = 2;
      emitter.fire(0);
      expect(log.getAndClearEntries(), ['run 2']);
      run.dispose();
      expect(emitter.hasListeners, isFalse);
    });

    test('an event without a value does not stop the others', () {
      final emitter = ds.add(Emitter<int>());
      var isBad = true;
      final value = observableFromEvent<int, int>(
        emitter.event,
        (_) => isBad ? throw 'bad' : 7,
      );
      final source = ObservableValue(1);
      final parity = derived((reader) => source.read(reader) % 2);
      final d = derived<int?>(
        (reader) => parity.read(reader) + value.read(reader),
      );
      ds.add(
        autorun((reader) {
          log.log('first ${parity.read(reader)}');
          value.read(reader);
        }),
      );
      ds.add(autorun((reader) => log.log('second ${d.read(reader)}')));
      ds.add(autorun((reader) => log.log('third ${source.read(reader)}')));
      expect(log.getAndClearEntries(), [
        'first 1',
        'error: bad',
        'error: bad',
        'second null',
        'third 1',
      ]);

      source.set(3, null);
      expect(log.getAndClearEntries(), ['third 3']);
      d.reportChanges();
      expect(d.get(), isNull);
      expect(log.getAndClearEntries(), isEmpty);

      isBad = false;
      emitter.fire(0);
      expect(log.getAndClearEntries(), ['first 1', 'second 8']);
    });

    test('a tracker with an event without a value fails once', () {
      final emitter = ds.add(Emitter<int>());
      var calls = 0;
      var isBad = true;
      final value = observableFromEvent<int, int>(emitter.event, (_) {
        calls++;
        return isBad ? throw 'bad' : 7;
      });
      final source = ObservableValue(1);
      final d = derivedHandleChanges<int?, RecordedChanges, Never>(
        (reader, _) => source.read(reader),
        changeTracker: recordChanges([source, value]),
      );
      ds.add(keepObserved(d));
      expect(d.get(), isNull);
      expect(d.get(), isNull);
      d.reportChanges();
      expect(calls, 1);
      expect(log.getAndClearEntries(), ['error: bad']);
      source.set(2, null);
      isBad = false;
      emitter.fire(0);
      expect(d.get(), 2);
    });

    test(
      'an unobserved derived keeps an observer that its computation brings',
      () {
        for (final fails in [false, true]) {
          final source = ObservableValue(1);
          final trigger = ObservableValue(false);
          var isFirst = true;
          final d = derived<int?>((reader) {
            final value = source.read(reader);
            if (isFirst) {
              isFirst = false;
              trigger.set(true, null);
              if (fails) {
                throw 'first';
              }
            }
            return value;
          });
          final run = autorun((reader) {
            if (trigger.read(reader)) {
              log.log('run ${d.read(reader)}');
            }
          });
          if (fails) {
            expect(d.get, throwsA('first'));
          } else {
            expect(d.get(), 1);
          }
          source.set(2, null);
          source.set(3, null);
          expect(log.getAndClearEntries(), ['run 1', 'run 2', 'run 3']);
          run.dispose();
        }
      },
    );

    test('recomputeInitiallyAndOnChange goes on after its function threw', () {
      final value = ObservableValue(0);
      final store = ds.add(DisposableStore());
      value.recomputeInitiallyAndOnChange(store, (v) {
        log.log('value $v');
        if (v == 1) {
          throw 'one';
        }
      });
      expect(() => value.set(1, null), throwsA('one'));
      value.set(2, null);
      expect(log.getAndClearEntries(), ['value 0', 'value 1', 'value 2']);
    });

    test('a signal from an event', () {
      final emitter = ds.add(Emitter<int>());
      final signal = observableSignalFromEvent(emitter.event);
      final run = autorun((reader) {
        signal.read(reader);
        log.log('run');
      });
      emitter
        ..fire(1)
        ..fire(1);
      expect(log.getAndClearEntries(), ['run', 'run', 'run']);
      run.dispose();
      expect(emitter.hasListeners, isFalse);
    });

    test('Event.fromObservable keeps one observer', () {
      final value = LoggingObservableValue('value', 0, log);
      final store = ds.add(DisposableStore());
      final event = Event.fromObservable(value, store);
      expect(log.getAndClearEntries(), isEmpty);
      final a = event.listen((e) => log.log('a $e'));
      final b = event.listen((e) => log.log('b $e'));
      expect(log.getAndClearEntries(), [
        'value.firstObserverAdded',
        'value.get',
      ]);
      transaction((tx) {
        value
          ..set(1, tx)
          ..set(2, tx);
      });
      expect(log.getAndClearEntries(), [
        'value.set (value 1)',
        'value.set (value 2)',
        'value.get',
        'value.get',
        'a 2',
        'b 2',
      ]);
      a.dispose();
      expect(log.getAndClearEntries(), isEmpty);
      b.dispose();
      expect(log.getAndClearEntries(), ['value.lastObserverRemoved']);

      ds.add(event.listen((_) {}));
      log.getAndClearEntries();
      store.dispose();
      expect(log.getAndClearEntries(), ['value.lastObserverRemoved']);
    });

    test('Event.fromObservableLight has an observer for each listener', () {
      final value = ObservableValue(0);
      final even = derived((reader) => value.read(reader).isEven);
      final event = Event.fromObservableLight(even);
      final a = event.listen((_) => log.log('a'));
      event.listen((_) => log.log('b'));
      value
        ..set(2, null)
        ..set(3, null);
      expect(log.getAndClearEntries(), ['a', 'b']);
      a.dispose();
      value
        ..set(5, null)
        ..set(6, null);
      expect(log.getAndClearEntries(), ['b']);
    });
  });

  group('transactions', () {
    test('end although the function throws', () {
      final value = ObservableValue(0);
      ds.add(autorun((reader) => log.log('${value.read(reader)}')));
      expect(
        () => transaction((tx) {
          value.set(1, tx);
          throw 'stop';
        }),
        throwsA('stop'),
      );
      expect(log.getAndClearEntries(), ['0', '1']);
    });

    test('one that is over is reported', () {
      final value = ObservableValue(0);
      ds.add(autorun((reader) => log.log('${value.read(reader)}')));
      late ITransaction finished;
      transaction((tx) => finished = tx);
      log.getAndClearEntries();
      value.set(1, finished);
      final entries = log.getAndClearEntries();
      expect(entries.first, contains('Transaction already finished!'));
      // As upstream: the observer hears of the change after the update has
      // ended, and runs with the next one.
      expect(entries, hasLength(1));
      value.set(1, null);
      expect(log.getAndClearEntries(), isEmpty);
      value.set(2, null);
      expect(log.getAndClearEntries(), ['2']);

      (finished as TransactionImpl).finish();
      expect(
        log.getAndClearEntries().single,
        contains('has already been called'),
      );
    });
  });

  group('observers', () {
    test('one that joins and leaves during an update', () {
      final source = ObservableValue(0);
      final d = derived((reader) => source.read(reader));
      ds.add(autorun((reader) => d.read(reader)));
      final observer = _Observer(log);
      transaction((tx) {
        source.set(1, tx);
        d.addObserver(observer);
        expect(log.getAndClearEntries(), ['begin']);
        d.addObserver(observer);
        expect(log.getAndClearEntries(), isEmpty);
        // It gets its end of the update when that ends.
        d.removeObserver(observer);
        expect(log.getAndClearEntries(), isEmpty);
        // It never got the end, so that there is no second begin.
        d.addObserver(observer);
        expect(log.getAndClearEntries(), isEmpty);
        d
          ..removeObserver(observer)
          ..removeObserver(observer);
      });
      expect(log.getAndClearEntries(), ['end']);
      source.set(2, null);
      expect(log.getAndClearEntries(), isEmpty);
    });

    test('are told of a possible change once', () {
      final a = ObservableValue(0);
      final b = ObservableValue(0);
      final d = derived((reader) => a.read(reader) + b.read(reader));
      final observer = _Observer(log);
      d
        ..addObserver(observer)
        ..get();
      transaction((tx) {
        a.set(1, tx);
        expect(log.getAndClearEntries(), ['begin']);
        b.set(1, tx);
        expect(log.getAndClearEntries(), isEmpty);
        d.get();
        expect(log.getAndClearEntries(), ['change null']);
        b.set(2, tx);
        expect(log.getAndClearEntries(), ['possible']);
        a.set(2, tx);
        expect(log.getAndClearEntries(), isEmpty);
      });
      expect(log.getAndClearEntries(), ['end']);
      d.removeObserver(observer);
    });
  });

  group('autorun', () {
    test('stops in an endless loop', () {
      final value = ObservableValue(0);
      var runs = 0;
      ds.add(
        autorun((reader) {
          final v = value.read(reader);
          if (v > 0) {
            runs++;
            value.set(v + 1, null);
          }
        }, debugName: 'loop'),
      );
      value.set(1, null);
      // As many as in upstream
      expect(runs, 100);
      expect(
        log.getAndClearEntries().last,
        contains("Autorun 'loop' is stuck in an infinite update loop."),
      );
    });

    test('store and delayedStore', () {
      final value = ObservableValue(0);
      final run = autorun((reader) {
        final v = value.read(reader);
        reader.store.add(toDisposable(() => log.log('store $v')));
        reader.delayedStore.add(toDisposable(() => log.log('delayed $v')));
        log.log('run $v');
      });
      value.set(1, null);
      expect(log.getAndClearEntries(), [
        'run 0',
        'store 0',
        'run 1',
        'delayed 0',
      ]);
      run.dispose();
      expect(log.getAndClearEntries(), ['store 1', 'delayed 1']);
      run.dispose();
      expect(log.getAndClearEntries(), isEmpty);
    });

    test('has no store after it was disposed of', () {
      final value = ObservableValue(0);
      late final IDisposable run;
      run = autorun((reader) {
        if (value.read(reader) == 1) {
          run.dispose();
          expect(() => reader.store, throwsA(isBug));
          expect(() => reader.delayedStore, throwsA(isBug));
          log.log('end');
        }
      });
      value.set(1, null);
      expect(log.getAndClearEntries(), ['end']);
    });

    test('a reader cannot be used outside', () {
      late IReader reader;
      ds.add(autorun((r) => reader = r));
      expect(() => reader.store, throwsA(isBug));
      expect(() => reader.delayedStore, throwsA(isBug));

      derived((r) => reader = r).get();
      expect(() => reader.store, throwsA(isBug));
      expect(() => reader.delayedStore, throwsA(isBug));
      expect(() => reader.readObservable(ConstObservable(1)), throwsA(isBug));
      expect(
        () => (reader as IDerivedReader<Never>).reportChange,
        returnsNormally,
      );
    });
  });

  group('changes', () {
    test('recordChanges has the values', () {
      final a = ObservableValueWithChange<int, String>(0, debugName: 'a');
      final b = ObservableValue('x', debugName: 'b');
      final other = ObservableValue(0);
      ds.add(
        autorunHandleChanges((reader, changes) {
          other.read(reader);
          log.log(
            '${changes.valueOf(a)} ${changes.valueOf(b)} '
            '${[for (final c in changes.changes) '${c.observable.debugName} ${c.change}']}',
          );
          expect(() => changes.valueOf(other), throwsArgumentError);
        }, changeTracker: recordChanges([a, b])),
      );
      transaction((tx) {
        a
          ..set(1, tx, 'plus one')
          ..set(2, tx);
        b.set('y', tx);
        other.set(1, tx);
      });
      expect(log.getAndClearEntries(), [
        '0 x []',
        '2 y [a plus one, a null, b null]',
      ]);
    });

    test('runOnChange leaves out changes without a description', () {
      final value = ObservableValueWithChange<int, String>(0);
      ds.add(
        runOnChange<int, String>(value, (value, previous, deltas) {
          log.log('$previous to $value $deltas');
        }),
      );
      transaction((tx) {
        value
          ..set(1, tx, 'one')
          ..set(2, tx)
          ..set(2, tx)
          ..set(2, tx, 'same');
      });
      expect(log.getAndClearEntries(), ['0 to 2 [one, same]']);
    });

    test('runOnChange is silent when it runs again without a change', () {
      final value = ObservableValue(0);
      final other = ObservableValue(0);
      final inner = derived((reader) {
        final result = value.read(reader);
        // Makes the reaction unsure while it asks for changes
        if (result == 1) {
          other.set(other.get() + 1, null);
        }
        return other.read(reader) * 0;
      });
      final outer = derived((reader) {
        log.log('compute');
        return inner.read(reader);
      });
      ds.add(
        runOnChange<int, Never>(outer, (value, previous, _) {
          log.log('$previous to $value');
        }),
      );
      expect(log.getAndClearEntries(), ['compute']);
      value.set(1, null);
      expect(log.getAndClearEntries(), isEmpty);
    });

    test('reportChange tells the observers although the value is equal', () {
      final value = ObservableValue(0);
      final d = derivedHandleChanges<int, List<int>, String>((reader, _) {
        if (value.read(reader) > 0) {
          reader.reportChange('reported');
        }
        return 0;
      }, changeTracker: _Tracker(value, log));
      final observer = _Observer(log);
      d
        ..addObserver(observer)
        ..get();
      value.set(1, null);
      log.getAndClearEntries();
      d.get();
      expect(log.getAndClearEntries(), ['change reported']);
      d.removeObserver(observer);
    });
  });

  group('derived', () {
    test('onLastObserverRemoved', () {
      final d = derived(
        (_) => 1,
        onLastObserverRemoved: () => log.log('removed'),
      );
      final observer = _Observer(log);
      d
        ..addObserver(observer)
        ..get()
        ..removeObserver(observer);
      expect(log.getAndClearEntries(), ['removed']);
      d.get();
      expect(log.getAndClearEntries(), ['removed']);
    });

    test('derivedDisposable disposes of the last value', () {
      final value = ObservableValue(0);
      final d = derivedDisposable((reader) {
        final v = value.read(reader);
        return v == 1 ? null : toDisposable(() => log.log('disposed $v'));
      });
      final run = autorun((reader) => log.log('${d.read(reader) == null}'));
      value
        ..set(1, null)
        ..set(2, null);
      expect(log.getAndClearEntries(), [
        'false',
        'disposed 0',
        'true',
        'false',
      ]);
      run.dispose();
      expect(log.getAndClearEntries(), ['disposed 2']);
    });

    test('derivedDisposable leaves nothing when it is read meanwhile', () {
      final value = ObservableValue(0);
      var id = 0;
      late final IObservable<IDisposable> d;
      d = derivedDisposable((reader) {
        final current = id++;
        if (current == 0) {
          // Starts a reaction that reads the same value and ends again.
          value.set(1, null);
        }
        return toDisposable(() => log.log('disposed $current'));
      });
      final run = autorun((reader) {
        if (value.read(reader) == 1) {
          d.get();
        }
      });
      d.get();
      expect(log.getAndClearEntries(), ['disposed 1', 'disposed 0']);
      run.dispose();
    });

    test('a reader does not work before the computation', () {
      final d = Derived<int, Null, Never>((_) => 1, (a, b) => a == b);
      expect(() => d.store, throwsA(isA<BugIndicatingError>()));
      expect(
        () => d.readObservable(ObservableValue(0)),
        throwsA(isA<BugIndicatingError>()),
      );
    });

    test('that reads itself in a circle', () {
      for (final allowsNull in [false, true]) {
        IObservable<num?> create(num? Function(IReader reader) compute) =>
            allowsNull
            ? derived<num?>(compute)
            : derived<num>((reader) => compute(reader)!);
        final source = ObservableValue(1);
        late final IObservable<num?> second;
        final first = create((r) => source.read(r) + (second.read(r) ?? 0));
        second = create((r) => first.read(r) ?? 0);
        final run = autorun((r) => log.log('run ${first.read(r)}'));
        expect(
          log.getAndClearEntries(),
          allowsNull
              // Null stands for upstream's undefined.
              ? ['run 1']
              : List.filled(
                  3,
                  'error: BugIndicatingError: '
                  'Cyclic deriveds are not supported yet!',
                ),
        );
        run.dispose();
      }
    });

    test('finds a cycle of updates', () {
      final d = Derived<int, Null, Never>((_) => 1, (a, b) => a == b);
      final observer = _CyclicObserver(d);
      d.addObserver(observer);
      expect(() => d.beginUpdate(d), throwsA(isBug));
      d.removeObserver(observer);
    });
  });

  group('waitForState', () {
    test('ends with the error that isError gives', () async {
      final value = ObservableValue(0);
      final future = waitForState(
        value,
        (state) => state == 2,
        isError: (state) => state == 1 ? 'one' : null,
      );
      value.set(1, null);
      await expectLater(future, throwsA('one'));
    });

    test('can be canceled', () async {
      final value = LoggingObservableValue('value', 0, log);
      final source = ds.add(CancellationTokenSource());
      final future = waitForState(
        value,
        (state) => state == 1,
        cancellationToken: source.token,
      );
      log.getAndClearEntries();
      source.cancel();
      expect(log.getAndClearEntries(), ['value.lastObserverRemoved']);
      value.set(1, null);
      await expectLater(future, throwsA(isA<CancellationError>()));

      await expectLater(
        waitForState(
          value,
          (state) => state == 2,
          cancellationToken: source.token,
        ),
        throwsA(isA<CancellationError>()),
      );
      expect(log.getAndClearEntries().last, 'value.lastObserverRemoved');
    });

    test('can be canceled by its own function', () async {
      final value = ObservableValue(0);
      final source = ds.add(CancellationTokenSource());
      final future = waitForState(value, (state) {
        if (state == 1) {
          source.cancel();
        }
        return state == 1;
      }, cancellationToken: source.token);
      value.set(1, null);
      await expectLater(future, throwsA(isA<CancellationError>()));
      expect(log.getAndClearEntries(), isEmpty);
    });

    test('a null state can be an error', () async {
      await expectLater(
        waitForState(
          ObservableValue<int?>(null),
          (_) => false,
          isError: (state) => state == null,
        ),
        throwsStateError,
      );
    });
  });
}

/// Records each change of [_source] as a number.
class _Tracker(final IObservable<Object?> _source, final Log _log)
    implements IChangeTracker<List<int>> {
  Object? beforeUpdateError;
  Object? handleChangeError;
  bool isRelevant = true;

  @override
  List<int> createChangeSummary(List<int>? previousChangeSummary) => [];

  @override
  bool handleChange(ChangeContext context, List<int> changeSummary) {
    if (handleChangeError case final error?) {
      throw error;
    }
    if (!context.didChange(_source)) {
      _log.log('unknown observable');
    }
    changeSummary.add(changeSummary.length);
    return isRelevant;
  }

  @override
  void beforeUpdate(IReader reader, List<int> changeSummary) {
    if (beforeUpdateError case final error?) {
      throw error;
    }
  }
}

/// Reads [_tracked] and then throws [error], if there is one. Records which
/// observable has changed.
class _ReadingTracker(final IObservable<int> _tracked)
    implements IChangeTracker<List<String>> {
  Object? error;
  Object? summaryError;
  late IReader lastReader;

  @override
  List<String> createChangeSummary(List<String>? previousChangeSummary) =>
      summaryError == null ? [] : throw summaryError!;

  @override
  bool handleChange(ChangeContext context, List<String> changeSummary) {
    changeSummary.add(context.changedObservable.debugName);
    return true;
  }

  @override
  void beforeUpdate(IReader reader, List<String> changeSummary) {
    lastReader = reader;
    _tracked.read(reader);
    if (error case final error?) {
      throw error;
    }
  }
}

class _Observer(final Log _log) implements IObserver {
  @override
  void beginUpdate(IObservable<Object?> observable) => _log.log('begin');

  @override
  void endUpdate(IObservable<Object?> observable) => _log.log('end');

  @override
  void handlePossibleChange(IObservable<Object?> observable) =>
      _log.log('possible');

  @override
  void handleChange(IObservable<Object?> observable, Object? change) =>
      _log.log('change $change');
}

/// Starts an update of what it observes when that starts one.
class _CyclicObserver(final IObserver _observed) implements IObserver {
  @override
  void beginUpdate(IObservable<Object?> observable) =>
      _observed.beginUpdate(observable);

  @override
  void endUpdate(IObservable<Object?> observable) {}

  @override
  void handlePossibleChange(IObservable<Object?> observable) {}

  @override
  void handleChange(IObservable<Object?> observable, Object? change) {}
}

class _FunctionTracker(final void Function() _beforeUpdate)
    implements IChangeTracker<Null> {
  @override
  Null createChangeSummary(Null previousChangeSummary) => null;

  @override
  bool handleChange(ChangeContext context, Null changeSummary) => true;

  @override
  void beforeUpdate(IReader reader, Null changeSummary) => _beforeUpdate();
}

class _SummaryTracker(final void Function() _createSummary)
    implements IChangeTracker<List<Object?>> {
  @override
  List<Object?> createChangeSummary(List<Object?>? previousChangeSummary) {
    if (previousChangeSummary != null) {
      _createSummary();
    }
    return [];
  }

  @override
  bool handleChange(ChangeContext context, List<Object?> changeSummary) {
    changeSummary.add(context.change);
    return true;
  }

  @override
  void beforeUpdate(IReader reader, List<Object?> changeSummary) {}
}
