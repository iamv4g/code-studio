// Upstream: src/vs/base/test/common/observables/observable.test.ts

import 'package:donaco/src/base/common/cancellation.dart';
import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/base/common/event.dart';
import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:donaco/src/base/common/observable.dart';
import 'package:test/test.dart';

import '../utils.dart';
import 'utils.dart';

void main() {
  group('observables', () {
    final ds = ensureNoDisposablesAreLeakedInTestSuite();

    // Read these tests to understand how to use observables.
    group('tutorial', () {
      test('observable + autorun', () {
        final log = Log();
        // This creates a variable that stores a value and whose value changes can be observed.
        // The name is only used for debugging purposes.
        // The second arg is the initial value.
        final myObservable = ObservableValue(0);

        // This creates an autorun: It runs immediately and then again whenever any of the
        // dependencies change. Dependencies are tracked by reading observables with the 'reader' parameter.
        //
        // The @description is only used for debugging purposes.
        // The autorun has to be disposed! This is very important.
        ds.add(
          autorun((reader) {
            // This code is run immediately.

            // Use the 'reader' to read observable values and track the dependency to them.
            // If you use 'observable.get()' instead of 'observable.read(reader)', you will just
            // get the value and not subscribe to it.
            log.log(
              'myAutorun.run(myObservable: ${myObservable.read(reader)})',
            );

            // Now that all dependencies are tracked, the autorun is re-run whenever any of the
            // dependencies change.
          }),
        );
        // The autorun runs immediately
        expect(log.getAndClearEntries(), ['myAutorun.run(myObservable: 0)']);

        // We set the observable.
        myObservable.set(1, null);
        // -> The autorun runs again when any read observable changed
        expect(log.getAndClearEntries(), ['myAutorun.run(myObservable: 1)']);

        // We set the observable again.
        myObservable.set(1, null);
        // -> The autorun does not run again, because the observable didn't change.
        expect(log.getAndClearEntries(), isEmpty);

        // Transactions batch autorun runs
        transaction((tx) {
          myObservable.set(2, tx);
          // No auto-run ran yet, even though the value changed!
          expect(log.getAndClearEntries(), isEmpty);

          myObservable.set(3, tx);
          expect(log.getAndClearEntries(), isEmpty);
        });
        // Only at the end of the transaction the autorun re-runs
        expect(log.getAndClearEntries(), ['myAutorun.run(myObservable: 3)']);

        // Note that the autorun did not see the intermediate value '2'!
      });

      test('derived + autorun', () {
        final log = Log();
        final observable1 = ObservableValue(0);
        final observable2 = ObservableValue(0);

        // A derived value is an observable that is derived from other observables.
        final myDerived = derived((reader) {
          final value1 = observable1.read(
            reader,
          ); // Use the reader to track dependencies.
          final value2 = observable2.read(reader);
          final sum = value1 + value2;
          log.log('myDerived.recompute: $value1 + $value2 = $sum');
          return sum;
        });

        // We create an autorun that reacts on changes to our derived value.
        ds.add(
          autorun((reader) {
            // Autoruns work with observable values and deriveds - in short, they work with any observable.
            log.log('myAutorun(myDerived: ${myDerived.read(reader)})');
          }),
        );
        // autorun runs immediately
        expect(log.getAndClearEntries(), [
          'myDerived.recompute: 0 + 0 = 0',
          'myAutorun(myDerived: 0)',
        ]);

        observable1.set(1, null);
        // and on changes...
        expect(log.getAndClearEntries(), [
          'myDerived.recompute: 1 + 0 = 1',
          'myAutorun(myDerived: 1)',
        ]);

        observable2.set(1, null);
        // ... of any dependency.
        expect(log.getAndClearEntries(), [
          'myDerived.recompute: 1 + 1 = 2',
          'myAutorun(myDerived: 2)',
        ]);

        // Now we change multiple observables in a transaction to batch process the effects.
        transaction((tx) {
          observable1.set(5, tx);
          expect(log.getAndClearEntries(), isEmpty);

          observable2.set(5, tx);
          expect(log.getAndClearEntries(), isEmpty);
        });
        // When changing multiple observables in a transaction,
        // deriveds are only recomputed on demand.
        // (Note that you cannot see the intermediate value when 'obs1 == 5' and 'obs2 == 1')
        expect(log.getAndClearEntries(), [
          'myDerived.recompute: 5 + 5 = 10',
          'myAutorun(myDerived: 10)',
        ]);

        transaction((tx) {
          observable1.set(6, tx);
          expect(log.getAndClearEntries(), isEmpty);

          observable2.set(4, tx);
          expect(log.getAndClearEntries(), isEmpty);
        });
        // Now the autorun didn't run again, because its dependency changed from 10 to 10 (= no change).
        expect(log.getAndClearEntries(), ['myDerived.recompute: 6 + 4 = 10']);
      });

      test('read during transaction', () {
        final log = Log();
        final observable1 = ObservableValue(0);
        final observable2 = ObservableValue(0);

        final myDerived = derived((reader) {
          final value1 = observable1.read(reader);
          final value2 = observable2.read(reader);
          final sum = value1 + value2;
          log.log('myDerived.recompute: $value1 + $value2 = $sum');
          return sum;
        });

        ds.add(
          autorun((reader) {
            log.log('myAutorun(myDerived: ${myDerived.read(reader)})');
          }),
        );
        // autorun runs immediately
        expect(log.getAndClearEntries(), [
          'myDerived.recompute: 0 + 0 = 0',
          'myAutorun(myDerived: 0)',
        ]);

        transaction((tx) {
          observable1.set(-10, tx);
          expect(log.getAndClearEntries(), isEmpty);

          myDerived.get(); // This forces a (sync) recomputation of the current value!
          expect(log.getAndClearEntries(), [
            'myDerived.recompute: -10 + 0 = -10',
          ]);
          // This means, that even in transactions you can assume that all values you can read with 'get' and 'read' are up-to-date.
          // Read these values just might cause additional (potentially unneeded) recomputations.

          observable2.set(10, tx);
          expect(log.getAndClearEntries(), isEmpty);
        });
        // This autorun runs again, because its dependency changed from 0 to -10 and then back to 0.
        expect(log.getAndClearEntries(), [
          'myDerived.recompute: -10 + 10 = 0',
          'myAutorun(myDerived: 0)',
        ]);
      });

      test('get without observers', () {
        final log = Log();
        final observable1 = ObservableValue(0);

        // We set up some computeds.
        final computed1 = derived((reader) {
          final value1 = observable1.read(reader);
          final result = value1 % 3;
          log.log('recompute1: $value1 % 3 = $result');
          return result;
        });
        final computed2 = derived((reader) {
          final value1 = computed1.read(reader);
          final result = value1 * 2;
          log.log('recompute2: $value1 * 2 = $result');
          return result;
        });
        final computed3 = derived((reader) {
          final value1 = computed1.read(reader);
          final result = value1 * 3;
          log.log('recompute3: $value1 * 3 = $result');
          return result;
        });
        final computedSum = derived((reader) {
          final value1 = computed2.read(reader);
          final value2 = computed3.read(reader);
          final result = value1 + value2;
          log.log('recompute4: $value1 + $value2 = $result');
          return result;
        });
        expect(log.getAndClearEntries(), isEmpty);

        observable1.set(1, null);
        expect(log.getAndClearEntries(), isEmpty);

        // And now read the computed that dependens on all the others.
        log.log('value: ${computedSum.get()}');
        expect(log.getAndClearEntries(), [
          'recompute1: 1 % 3 = 1',
          'recompute2: 1 * 2 = 2',
          'recompute3: 1 * 3 = 3',
          'recompute4: 2 + 3 = 5',
          'value: 5',
        ]);

        log.log('value: ${computedSum.get()}');
        // Because there are no observers, the derived values are not cached (!), but computed from scratch.
        expect(log.getAndClearEntries(), [
          'recompute1: 1 % 3 = 1',
          'recompute2: 1 * 2 = 2',
          'recompute3: 1 * 3 = 3',
          'recompute4: 2 + 3 = 5',
          'value: 5',
        ]);

        final disposable = keepObserved(
          computedSum,
        ); // Use keepObserved to keep the cache.
        // You can also use 'computedSum.keepObserved(store)' for an inline experience.
        log.log('value: ${computedSum.get()}');
        expect(log.getAndClearEntries(), [
          'recompute1: 1 % 3 = 1',
          'recompute2: 1 * 2 = 2',
          'recompute3: 1 * 3 = 3',
          'recompute4: 2 + 3 = 5',
          'value: 5',
        ]);

        log.log('value: ${computedSum.get()}');
        expect(log.getAndClearEntries(), ['value: 5']);
        // Tada, no recomputations!

        observable1.set(2, null);
        // The keepObserved does not force deriveds to be recomputed! They are still lazy.
        expect(log.getAndClearEntries(), isEmpty);

        log.log('value: ${computedSum.get()}');
        // Those deriveds are recomputed on demand, i.e. when someone reads them.
        expect(log.getAndClearEntries(), [
          'recompute1: 2 % 3 = 2',
          'recompute2: 2 * 2 = 4',
          'recompute3: 2 * 3 = 6',
          'recompute4: 4 + 6 = 10',
          'value: 10',
        ]);
        log.log('value: ${computedSum.get()}');
        // ... and then cached again
        expect(log.getAndClearEntries(), ['value: 10']);

        disposable.dispose(); // Don't forget to dispose the keepAlive to prevent memory leaks!

        log.log('value: ${computedSum.get()}');
        // Which disables the cache again
        expect(log.getAndClearEntries(), [
          'recompute1: 2 % 3 = 2',
          'recompute2: 2 * 2 = 4',
          'recompute3: 2 * 3 = 6',
          'recompute4: 4 + 6 = 10',
          'value: 10',
        ]);

        log.log('value: ${computedSum.get()}');
        expect(log.getAndClearEntries(), [
          'recompute1: 2 % 3 = 2',
          'recompute2: 2 * 2 = 4',
          'recompute3: 2 * 3 = 6',
          'recompute4: 4 + 6 = 10',
          'value: 10',
        ]);

        // Why don't we just always keep the cache alive?
        // This is because in order to keep the cache alive, we have to keep our subscriptions to our dependencies alive,
        // which could cause memory-leaks.
        // So instead, when the last observer of a derived is disposed, we dispose our subscriptions to our dependencies.
        // 'keepObserved' just prevents this from happening.
      });

      test('autorun that receives deltas of signals', () {
        final log = Log();

        // A signal is an observable without a value.
        // However, it can ship change information when it is triggered.
        // Readers can process/aggregate this change information.
        final signal = ObservableSignal<({String msg})>();

        final disposable = autorunHandleChanges((reader, msgs) {
          // When handling the change, make sure to read the signal!
          signal.read(reader);
          log.log('msgs: ${msgs.join(', ')}');
        }, changeTracker: _MessageTracker(signal));

        signal.trigger(null, (msg: 'foobar'));

        transaction((tx) {
          // You can batch triggering signals.
          // No delta information is lost!
          signal.trigger(tx, (msg: 'hello'));
          signal.trigger(tx, (msg: 'world'));
        });

        expect(log.getAndClearEntries(), [
          'msgs: ',
          'msgs: foobar',
          'msgs: hello, world',
        ]);

        disposable.dispose();
      });

      // That is the end of the tutorial.
      // There are lots of utilities you can explore now, like 'observableFromEvent', 'Event.fromObservableLight',
      // autorunWithStore, observableWithStore and so on.
    });

    test('topological order', () {
      final log = Log();
      final myObservable1 = ObservableValue(0);
      final myObservable2 = ObservableValue(0);

      final myComputed1 = derived((reader) {
        final value1 = myObservable1.read(reader);
        final value2 = myObservable2.read(reader);
        final sum = value1 + value2;
        log.log(
          'myComputed1.recompute(myObservable1: $value1 + myObservable2: $value2 = $sum)',
        );
        return sum;
      });

      final myComputed2 = derived((reader) {
        final value1 = myComputed1.read(reader);
        final value2 = myObservable1.read(reader);
        final value3 = myObservable2.read(reader);
        final sum = value1 + value2 + value3;
        log.log(
          'myComputed2.recompute(myComputed1: $value1 + myObservable1: $value2 + myObservable2: $value3 = $sum)',
        );
        return sum;
      });

      final myComputed3 = derived((reader) {
        final value1 = myComputed2.read(reader);
        final value2 = myObservable1.read(reader);
        final value3 = myObservable2.read(reader);
        final sum = value1 + value2 + value3;
        log.log(
          'myComputed3.recompute(myComputed2: $value1 + myObservable1: $value2 + myObservable2: $value3 = $sum)',
        );
        return sum;
      });

      ds.add(
        autorun((reader) {
          log.log('myAutorun.run(myComputed3: ${myComputed3.read(reader)})');
        }),
      );
      expect(log.getAndClearEntries(), [
        'myComputed1.recompute(myObservable1: 0 + myObservable2: 0 = 0)',
        'myComputed2.recompute(myComputed1: 0 + myObservable1: 0 + myObservable2: 0 = 0)',
        'myComputed3.recompute(myComputed2: 0 + myObservable1: 0 + myObservable2: 0 = 0)',
        'myAutorun.run(myComputed3: 0)',
      ]);

      myObservable1.set(1, null);
      expect(log.getAndClearEntries(), [
        'myComputed1.recompute(myObservable1: 1 + myObservable2: 0 = 1)',
        'myComputed2.recompute(myComputed1: 1 + myObservable1: 1 + myObservable2: 0 = 2)',
        'myComputed3.recompute(myComputed2: 2 + myObservable1: 1 + myObservable2: 0 = 3)',
        'myAutorun.run(myComputed3: 3)',
      ]);

      transaction((tx) {
        myObservable1.set(2, tx);
        myComputed2.get();
        expect(log.getAndClearEntries(), [
          'myComputed1.recompute(myObservable1: 2 + myObservable2: 0 = 2)',
          'myComputed2.recompute(myComputed1: 2 + myObservable1: 2 + myObservable2: 0 = 4)',
        ]);

        myObservable1.set(3, tx);
        myComputed2.get();
        expect(log.getAndClearEntries(), [
          'myComputed1.recompute(myObservable1: 3 + myObservable2: 0 = 3)',
          'myComputed2.recompute(myComputed1: 3 + myObservable1: 3 + myObservable2: 0 = 6)',
        ]);
      });
      expect(log.getAndClearEntries(), [
        'myComputed3.recompute(myComputed2: 6 + myObservable1: 3 + myObservable2: 0 = 9)',
        'myAutorun.run(myComputed3: 9)',
      ]);
    });

    group('from event', () {
      ({
        Log log,
        void Function(int? value) setValue,
        IObservable<int?> observable,
      })
      init() {
        final log = Log();

        int? value = 0;
        final eventEmitter = Emitter<void>();

        var id = 0;
        final observable = observableFromEvent(
          Event<void>((handler) {
            final curId = id++;
            log.log('subscribed handler $curId');
            final disposable = eventEmitter.event.listen(handler);

            return toDisposable(() {
              log.log('unsubscribed handler $curId');
              disposable.dispose();
            });
          }),
          (_) {
            log.log('compute value $value');
            return value;
          },
        );

        return (
          log: log,
          setValue: (newValue) {
            value = newValue;
            eventEmitter.fire(null);
          },
          observable: observable,
        );
      }

      test('Handle undefined', () {
        final (:log, :setValue, :observable) = init();

        setValue(null);

        final autorunDisposable = autorun((reader) {
          observable.read(reader);
          log.log('autorun, value: ${observable.read(reader)}');
        });

        expect(log.getAndClearEntries(), [
          'subscribed handler 0',
          'compute value null',
          'autorun, value: null',
        ]);

        setValue(1);

        expect(log.getAndClearEntries(), [
          'compute value 1',
          'autorun, value: 1',
        ]);

        autorunDisposable.dispose();

        expect(log.getAndClearEntries(), ['unsubscribed handler 0']);
      });

      test('basic', () {
        final (:log, :setValue, :observable) = init();

        final shouldReadObservable = ObservableValue(true);

        final autorunDisposable = autorun((reader) {
          if (shouldReadObservable.read(reader)) {
            observable.read(reader);
            log.log(
              'autorun, should read: true, value: ${observable.read(reader)}',
            );
          } else {
            log.log('autorun, should read: false');
          }
        });
        expect(log.getAndClearEntries(), [
          'subscribed handler 0',
          'compute value 0',
          'autorun, should read: true, value: 0',
        ]);

        // Cached get
        log.log('get value: ${observable.get()}');
        expect(log.getAndClearEntries(), ['get value: 0']);

        setValue(1);
        // Trigger autorun, no unsub/sub
        expect(log.getAndClearEntries(), [
          'compute value 1',
          'autorun, should read: true, value: 1',
        ]);

        // Unsubscribe when not read
        shouldReadObservable.set(false, null);
        expect(log.getAndClearEntries(), [
          'autorun, should read: false',
          'unsubscribed handler 0',
        ]);

        shouldReadObservable.set(true, null);
        expect(log.getAndClearEntries(), [
          'subscribed handler 1',
          'compute value 1',
          'autorun, should read: true, value: 1',
        ]);

        autorunDisposable.dispose();
        expect(log.getAndClearEntries(), ['unsubscribed handler 1']);
      });

      test('get without observers', () {
        final (:log, setValue: _, :observable) = init();
        expect(log.getAndClearEntries(), isEmpty);

        log.log('get value: ${observable.get()}');
        // Not cached or subscribed
        expect(log.getAndClearEntries(), ['compute value 0', 'get value: 0']);

        log.log('get value: ${observable.get()}');
        // Still not cached or subscribed
        expect(log.getAndClearEntries(), ['compute value 0', 'get value: 0']);
      });

      test('last observer removed while handling event', () {
        final (:log, :setValue, :observable) = init();
        int? firstValue;
        late final IDisposable firstObserver;
        firstObserver = autorun((reader) {
          firstValue = observable.read(reader);
          if (firstValue == 1) {
            firstObserver.dispose();
          }
        });

        expect(firstValue, 0);
        expect(log.getAndClearEntries(), [
          'subscribed handler 0',
          'compute value 0',
        ]);

        setValue(1);
        expect(firstValue, 1);
        expect(log.getAndClearEntries(), [
          'compute value 1',
          'unsubscribed handler 0',
        ]);

        int? secondValue;
        final secondObserver = autorun((reader) {
          secondValue = observable.read(reader);
        });

        expect(secondValue, 1);
        expect(log.getAndClearEntries(), [
          'subscribed handler 1',
          'compute value 1',
        ]);

        secondObserver.dispose();
        expect(log.getAndClearEntries(), ['unsubscribed handler 1']);
      });
    });

    test(
      'reading derived in transaction unsubscribes unnecessary observables',
      () {
        final log = Log();

        final shouldReadObservable = ObservableValue(true);
        final myObs1 = LoggingObservableValue('myObs1', 0, log);
        final myComputed = derived((reader) {
          log.log('myComputed.recompute');
          if (shouldReadObservable.read(reader)) {
            return myObs1.read(reader);
          }
          return 1;
        });
        ds.add(
          autorun((reader) {
            final value = myComputed.read(reader);
            log.log('myAutorun: $value');
          }),
        );
        expect(log.getAndClearEntries(), [
          'myComputed.recompute',
          'myObs1.firstObserverAdded',
          'myObs1.get',
          'myAutorun: 0',
        ]);

        transaction((tx) {
          myObs1.set(1, tx);
          expect(log.getAndClearEntries(), ['myObs1.set (value 1)']);

          shouldReadObservable.set(false, tx);
          expect(log.getAndClearEntries(), isEmpty);

          myComputed.get();
          expect(log.getAndClearEntries(), [
            'myComputed.recompute',
            'myObs1.lastObserverRemoved',
          ]);
        });
        expect(log.getAndClearEntries(), ['myAutorun: 1']);
      },
    );

    test('avoid recomputation of deriveds that are no longer read', () {
      final log = Log();

      final myObsShouldRead = LoggingObservableValue(
        'myObsShouldRead',
        true,
        log,
      );
      final myObs1 = LoggingObservableValue('myObs1', 0, log);

      final myComputed1 = derived((reader) {
        final myObs1Val = myObs1.read(reader);
        final result = myObs1Val % 10;
        log.log('myComputed1(myObs1: $myObs1Val): Computed $result');
        return myObs1Val;
      });

      ds.add(
        autorun((reader) {
          final shouldRead = myObsShouldRead.read(reader);
          if (shouldRead) {
            final v = myComputed1.read(reader);
            log.log('myAutorun(shouldRead: true, myComputed1: $v): run');
          } else {
            log.log('myAutorun(shouldRead: false): run');
          }
        }),
      );
      expect(log.getAndClearEntries(), [
        'myObsShouldRead.firstObserverAdded',
        'myObsShouldRead.get',
        'myObs1.firstObserverAdded',
        'myObs1.get',
        'myComputed1(myObs1: 0): Computed 0',
        'myAutorun(shouldRead: true, myComputed1: 0): run',
      ]);

      transaction((tx) {
        myObsShouldRead.set(false, tx);
        myObs1.set(1, tx);
        expect(log.getAndClearEntries(), [
          'myObsShouldRead.set (value false)',
          'myObs1.set (value 1)',
        ]);
      });
      // myComputed1 should not be recomputed here, even though its dependency myObs1 changed!
      expect(log.getAndClearEntries(), [
        'myObsShouldRead.get',
        'myAutorun(shouldRead: false): run',
        'myObs1.lastObserverRemoved',
      ]);

      transaction((tx) {
        myObsShouldRead.set(true, tx);
        expect(log.getAndClearEntries(), ['myObsShouldRead.set (value true)']);
      });
      expect(log.getAndClearEntries(), [
        'myObsShouldRead.get',
        'myObs1.firstObserverAdded',
        'myObs1.get',
        'myComputed1(myObs1: 1): Computed 1',
        'myAutorun(shouldRead: true, myComputed1: 1): run',
      ]);
    });

    group('autorun rerun on neutral change', () {
      test('autorun reruns on neutral observable double change', () {
        final log = Log();
        final myObservable = ObservableValue(0);

        ds.add(
          autorun((reader) {
            log.log(
              'myAutorun.run(myObservable: ${myObservable.read(reader)})',
            );
          }),
        );
        expect(log.getAndClearEntries(), ['myAutorun.run(myObservable: 0)']);

        transaction((tx) {
          myObservable.set(2, tx);
          expect(log.getAndClearEntries(), isEmpty);

          myObservable.set(0, tx);
          expect(log.getAndClearEntries(), isEmpty);
        });
        expect(log.getAndClearEntries(), ['myAutorun.run(myObservable: 0)']);
      });

      test(
        'autorun does not rerun on indirect neutral observable double change',
        () {
          final log = Log();
          final myObservable = ObservableValue(0);
          final myDerived = derived((reader) {
            final val = myObservable.read(reader);
            log.log('myDerived.read(myObservable: $val)');
            return val;
          });

          ds.add(
            autorun((reader) {
              log.log('myAutorun.run(myDerived: ${myDerived.read(reader)})');
            }),
          );
          expect(log.getAndClearEntries(), [
            'myDerived.read(myObservable: 0)',
            'myAutorun.run(myDerived: 0)',
          ]);

          transaction((tx) {
            myObservable.set(2, tx);
            expect(log.getAndClearEntries(), isEmpty);

            myObservable.set(0, tx);
            expect(log.getAndClearEntries(), isEmpty);
          });
          expect(log.getAndClearEntries(), ['myDerived.read(myObservable: 0)']);
        },
      );

      test('autorun reruns on indirect neutral observable double change when changes propagate', () {
        final log = Log();
        final myObservable = ObservableValue(0);
        final myDerived = derived((reader) {
          final val = myObservable.read(reader);
          log.log('myDerived.read(myObservable: $val)');
          return val;
        });

        ds.add(
          autorun((reader) {
            log.log('myAutorun.run(myDerived: ${myDerived.read(reader)})');
          }),
        );
        expect(log.getAndClearEntries(), [
          'myDerived.read(myObservable: 0)',
          'myAutorun.run(myDerived: 0)',
        ]);

        transaction((tx) {
          myObservable.set(2, tx);
          expect(log.getAndClearEntries(), isEmpty);

          myDerived.get(); // This marks the auto-run as changed
          expect(log.getAndClearEntries(), ['myDerived.read(myObservable: 2)']);

          myObservable.set(0, tx);
          expect(log.getAndClearEntries(), isEmpty);
        });
        expect(log.getAndClearEntries(), [
          'myDerived.read(myObservable: 0)',
          'myAutorun.run(myDerived: 0)',
        ]);
      });
    });

    test('self-disposing autorun', () {
      final log = Log();

      final observable1 = LoggingObservableValue('myObservable1', 0, log);
      final myObservable2 = LoggingObservableValue('myObservable2', 0, log);
      final myObservable3 = LoggingObservableValue('myObservable3', 0, log);

      late final IDisposable d;
      d = autorun((reader) {
        if (observable1.read(reader) >= 2) {
          expect(log.getAndClearEntries(), [
            'myObservable1.set (value 2)',
            'myObservable1.get',
          ]);

          myObservable2.read(reader);
          // First time this observable is read
          expect(log.getAndClearEntries(), [
            'myObservable2.firstObserverAdded',
            'myObservable2.get',
          ]);

          d.dispose();
          // Disposing removes all observers
          expect(log.getAndClearEntries(), [
            'myObservable1.lastObserverRemoved',
            'myObservable2.lastObserverRemoved',
          ]);

          myObservable3.read(reader);
          // This does not subscribe the observable, because the autorun is disposed
          expect(log.getAndClearEntries(), ['myObservable3.get']);
        }
      });
      expect(log.getAndClearEntries(), [
        'myObservable1.firstObserverAdded',
        'myObservable1.get',
      ]);

      observable1.set(1, null);
      expect(log.getAndClearEntries(), [
        'myObservable1.set (value 1)',
        'myObservable1.get',
      ]);

      observable1.set(2, null);
      // See asserts in the autorun
      expect(log.getAndClearEntries(), isEmpty);
    });

    test('changing observables in endUpdate', () {
      final log = Log();

      final myObservable1 = LoggingObservableValue('myObservable1', 0, log);
      final myObservable2 = LoggingObservableValue('myObservable2', 0, log);

      final myDerived1 = derived((reader) {
        final val = myObservable1.read(reader);
        log.log('myDerived1.read(myObservable: $val)');
        return val;
      });

      final myDerived2 = derived((reader) {
        final val = myObservable2.read(reader);
        if (val == 1) {
          myDerived1.read(reader);
        }
        log.log('myDerived2.read(myObservable: $val)');
        return val;
      });

      ds.add(
        autorun((reader) {
          final myDerived1Val = myDerived1.read(reader);
          final myDerived2Val = myDerived2.read(reader);
          log.log(
            'myAutorun.run(myDerived1: $myDerived1Val, myDerived2: $myDerived2Val)',
          );
        }),
      );

      transaction((tx) {
        myObservable2.set(1, tx);
        // end update of this observable will trigger endUpdate of myDerived1 and
        // the autorun and the autorun will add myDerived2 as observer to myDerived1
        myObservable1.set(1, tx);
      });
    });

    test('set dependency in derived', () {
      final log = Log();

      final myObservable = LoggingObservableValue('myObservable', 0, log);
      final myComputed = derived((reader) {
        var value = myObservable.read(reader);
        final origValue = value;
        log.log('myComputed(myObservable: $origValue): start computing');
        if (value % 3 != 0) {
          value++;
          myObservable.set(value, null);
        }
        log.log('myComputed(myObservable: $origValue): finished computing');
        return value;
      });

      ds.add(
        autorun((reader) {
          final value = myComputed.read(reader);
          log.log('myAutorun(myComputed: $value)');
        }),
      );
      expect(log.getAndClearEntries(), [
        'myObservable.firstObserverAdded',
        'myObservable.get',
        'myComputed(myObservable: 0): start computing',
        'myComputed(myObservable: 0): finished computing',
        'myAutorun(myComputed: 0)',
      ]);

      myObservable.set(1, null);
      expect(log.getAndClearEntries(), [
        'myObservable.set (value 1)',
        'myObservable.get',
        'myComputed(myObservable: 1): start computing',
        'myObservable.set (value 2)',
        'myComputed(myObservable: 1): finished computing',
        'myObservable.get',
        'myComputed(myObservable: 2): start computing',
        'myObservable.set (value 3)',
        'myComputed(myObservable: 2): finished computing',
        'myObservable.get',
        'myComputed(myObservable: 3): start computing',
        'myComputed(myObservable: 3): finished computing',
        'myAutorun(myComputed: 3)',
      ]);
    });

    test('set dependency in autorun', () {
      final log = Log();
      final myObservable = LoggingObservableValue('myObservable', 0, log);

      ds.add(
        autorun((reader) {
          final value = myObservable.read(reader);
          log.log('myAutorun(myObservable: $value): start');
          if (value != 0 && value < 4) {
            myObservable.set(value + 1, null);
          }
          log.log('myAutorun(myObservable: $value): end');
        }),
      );
      expect(log.getAndClearEntries(), [
        'myObservable.firstObserverAdded',
        'myObservable.get',
        'myAutorun(myObservable: 0): start',
        'myAutorun(myObservable: 0): end',
      ]);

      myObservable.set(1, null);
      expect(log.getAndClearEntries(), [
        'myObservable.set (value 1)',
        'myObservable.get',
        'myAutorun(myObservable: 1): start',
        'myObservable.set (value 2)',
        'myAutorun(myObservable: 1): end',
        'myObservable.get',
        'myAutorun(myObservable: 2): start',
        'myObservable.set (value 3)',
        'myAutorun(myObservable: 2): end',
        'myObservable.get',
        'myAutorun(myObservable: 3): start',
        'myObservable.set (value 4)',
        'myAutorun(myObservable: 3): end',
        'myObservable.get',
        'myAutorun(myObservable: 4): start',
        'myAutorun(myObservable: 4): end',
      ]);
    });

    test('get in transaction between sets', () {
      final log = Log();
      final myObservable = LoggingObservableValue('myObservable', 0, log);

      final myDerived1 = derived((reader) {
        final value = myObservable.read(reader);
        log.log('myDerived1(myObservable: $value): start computing');
        return value;
      });

      final myDerived2 = derived((reader) {
        final value = myDerived1.read(reader);
        log.log('myDerived2(myDerived1: $value): start computing');
        return value;
      });

      ds.add(
        autorun((reader) {
          final value = myDerived2.read(reader);
          log.log('myAutorun(myDerived2: $value)');
        }),
      );
      expect(log.getAndClearEntries(), [
        'myObservable.firstObserverAdded',
        'myObservable.get',
        'myDerived1(myObservable: 0): start computing',
        'myDerived2(myDerived1: 0): start computing',
        'myAutorun(myDerived2: 0)',
      ]);

      transaction((tx) {
        myObservable.set(1, tx);
        expect(log.getAndClearEntries(), ['myObservable.set (value 1)']);

        myDerived2.get();
        expect(log.getAndClearEntries(), [
          'myObservable.get',
          'myDerived1(myObservable: 1): start computing',
          'myDerived2(myDerived1: 1): start computing',
        ]);

        myObservable.set(2, tx);
        expect(log.getAndClearEntries(), ['myObservable.set (value 2)']);
      });
      expect(log.getAndClearEntries(), [
        'myObservable.get',
        'myDerived1(myObservable: 2): start computing',
        'myDerived2(myDerived1: 2): start computing',
        'myAutorun(myDerived2: 2)',
      ]);
    });

    test('bug: Dont reset states', () {
      final log = Log();
      final myObservable1 = LoggingObservableValue('myObservable1', 0, log);

      final myObservable2 = LoggingObservableValue('myObservable2', 0, log);
      final myDerived2 = derived((reader) {
        final val = myObservable2.read(reader);
        log.log('myDerived2.computed(myObservable2: $val)');
        return val % 10;
      });

      final myDerived3 = derived((reader) {
        final val1 = myObservable1.read(reader);
        final val2 = myDerived2.read(reader);
        log.log('myDerived3.computed(myDerived1: $val1, myDerived2: $val2)');
        return '$val1 + $val2';
      });

      ds.add(
        autorun((reader) {
          final val = myDerived3.read(reader);
          log.log('myAutorun(myDerived3: $val)');
        }),
      );
      expect(log.getAndClearEntries(), [
        'myObservable1.firstObserverAdded',
        'myObservable1.get',
        'myObservable2.firstObserverAdded',
        'myObservable2.get',
        'myDerived2.computed(myObservable2: 0)',
        'myDerived3.computed(myDerived1: 0, myDerived2: 0)',
        'myAutorun(myDerived3: 0 + 0)',
      ]);

      transaction((tx) {
        myObservable1.set(1, tx); // Mark myDerived 3 as stale
        expect(log.getAndClearEntries(), ['myObservable1.set (value 1)']);

        myObservable2.set(10, tx); // This is a non-change. myDerived3 should not be marked as possibly-depedency-changed!
        expect(log.getAndClearEntries(), ['myObservable2.set (value 10)']);
      });
      expect(log.getAndClearEntries(), [
        'myObservable1.get',
        'myObservable2.get',
        'myDerived2.computed(myObservable2: 10)',
        'myDerived3.computed(myDerived1: 1, myDerived2: 0)',
        'myAutorun(myDerived3: 1 + 0)',
      ]);
    });

    test('bug: Add observable in endUpdate', () {
      final myObservable1 = ObservableValue(0);
      final myObservable2 = ObservableValue(0);

      final myDerived1 = derived((reader) {
        return myObservable1.read(reader);
      });

      final myDerived2 = derived((reader) {
        return myObservable2.read(reader);
      });

      final myDerivedA1 = derived((reader) {
        final d1 = myDerived1.read(reader);
        if (d1 == 1) {
          // This adds an observer while myDerived is still in update mode.
          // When myDerived exits update mode, the observer shouldn't receive
          // more endUpdate than beginUpdate calls.
          myDerived2.read(reader);
        }
      });

      ds.add(
        autorun((reader) {
          myDerivedA1.read(reader);
        }),
      );

      ds.add(
        autorun((reader) {
          myDerived2.read(reader);
        }),
      );

      transaction((tx) {
        myObservable1.set(1, tx);
        myObservable2.set(1, tx);
      });
    });

    test('bug: fromObservableLight doesnt subscribe', () {
      final log = Log();
      final myObservable = LoggingObservableValue('myObservable', 0, log);

      final myDerived = derived((reader) {
        final val = myObservable.read(reader);
        log.log('myDerived.computed(myObservable2: $val)');
        return val % 10;
      });

      final e = Event.fromObservableLight(myDerived);
      log.log('event created');
      e.listen((_) {
        log.log('event fired');
      });

      myObservable.set(1, null);

      expect(log.getAndClearEntries(), [
        'event created',
        'myObservable.firstObserverAdded',
        'myObservable.get',
        'myDerived.computed(myObservable2: 0)',
        'myObservable.set (value 1)',
        'myObservable.get',
        'myDerived.computed(myObservable2: 1)',
        'event fired',
      ]);
    });

    test('bug: Event.fromObservable always should get events', () {
      final emitter = Emitter<int>();
      final log = Log();
      var i = 0;
      final obs = observableFromEvent(emitter.event, (_) => i);

      i++;
      emitter.fire(1);

      final evt2 = Event.fromObservable(obs);
      final d = evt2.listen((e) {
        log.log('event fired $e');
      });

      i++;
      emitter.fire(2);
      expect(log.getAndClearEntries(), ['event fired 2']);

      i++;
      emitter.fire(3);
      expect(log.getAndClearEntries(), ['event fired 3']);

      d.dispose();
    });

    test('dont run autorun after dispose', () {
      final log = Log();
      final myObservable = LoggingObservableValue('myObservable', 0, log);

      final d = autorun((reader) {
        final v = myObservable.read(reader);
        log.log('autorun, myObservable:$v');
      });

      transaction((tx) {
        myObservable.set(1, tx);
        d.dispose();
      });

      expect(log.getAndClearEntries(), [
        'myObservable.firstObserverAdded',
        'myObservable.get',
        'autorun, myObservable:0',
        'myObservable.set (value 1)',
        'myObservable.lastObserverRemoved',
      ]);
    });

    group('waitForState', () {
      test('resolve', () async {
        final log = Log();
        final myObservable = LoggingObservableValue(
          'myObservable',
          'initializing',
          log,
        );

        final p =
            waitForState(
              myObservable,
              (p) => p == 'ready',
              isError: (p) => p == 'error',
            ).then(
              (r) => log.log('resolved $r'),
              onError: (Object err) => log.log('rejected $err'),
            );

        expect(log.getAndClearEntries(), [
          'myObservable.firstObserverAdded',
          'myObservable.get',
        ]);

        myObservable.set('ready', null);

        expect(log.getAndClearEntries(), [
          'myObservable.set (value ready)',
          'myObservable.get',
          'myObservable.lastObserverRemoved',
        ]);

        await p;

        expect(log.getAndClearEntries(), ['resolved ready']);
      });

      test('resolveImmediate', () async {
        final log = Log();
        final myObservable = LoggingObservableValue(
          'myObservable',
          'ready',
          log,
        );

        final p =
            waitForState(
              myObservable,
              (p) => p == 'ready',
              isError: (p) => p == 'error',
            ).then(
              (r) => log.log('resolved $r'),
              onError: (Object err) => log.log('rejected $err'),
            );

        expect(log.getAndClearEntries(), [
          'myObservable.firstObserverAdded',
          'myObservable.get',
          'myObservable.lastObserverRemoved',
        ]);

        myObservable.set('error', null);

        expect(log.getAndClearEntries(), ['myObservable.set (value error)']);

        await p;

        expect(log.getAndClearEntries(), ['resolved ready']);
      });

      test('reject', () async {
        final log = Log();
        final myObservable = LoggingObservableValue(
          'myObservable',
          'initializing',
          log,
        );

        final p =
            waitForState(
              myObservable,
              (p) => p == 'ready',
              isError: (p) => p == 'error',
            ).then(
              (r) => log.log('resolved $r'),
              onError: (Object err) => log.log('rejected $err'),
            );

        expect(log.getAndClearEntries(), [
          'myObservable.firstObserverAdded',
          'myObservable.get',
        ]);

        myObservable.set('error', null);

        expect(log.getAndClearEntries(), [
          'myObservable.set (value error)',
          'myObservable.get',
          'myObservable.lastObserverRemoved',
        ]);

        await p;

        expect(log.getAndClearEntries(), ['rejected error']);
      });

      test('removes its cancellation listener once settled', () async {
        final onCancellationRequested = ds.add(Emitter<void>());
        final token = _Token(onCancellationRequested.event);
        final myObservable = ObservableValue('initializing');

        final settledLater = waitForState(
          myObservable,
          (state) => state == 'ready',
          cancellationToken: token,
        );
        myObservable.set('ready', null);
        final settledImmediately = waitForState(
          myObservable,
          (state) => state == 'ready',
          cancellationToken: token,
        );

        expect(
          [
            await settledLater,
            await settledImmediately,
            onCancellationRequested.hasListeners,
          ],
          ['ready', 'ready', false],
        );
      });

      test('derived as lazy', () {
        final store = DisposableStore();
        final log = Log();
        var i = 0;
        final d = derivedDisposable((_) {
          final id = i++;
          log.log('myDerived $id');
          return toDisposable(() => log.log('disposed $id'));
        });

        d.get();
        expect(log.getAndClearEntries(), ['myDerived 0', 'disposed 0']);
        d.get();
        expect(log.getAndClearEntries(), ['myDerived 1', 'disposed 1']);

        d.keepObserved(store);
        expect(log.getAndClearEntries(), isEmpty);
        d.get();
        expect(log.getAndClearEntries(), ['myDerived 2']);
        d.get();
        expect(log.getAndClearEntries(), isEmpty);

        store.dispose();

        expect(log.getAndClearEntries(), ['disposed 2']);
      });
    });

    test('observableValue', () {
      final log = Log();
      final myObservable1 = ObservableValue(0);
      final myObservable2 = ObservableValueWithChange<int, ({String message})>(
        0,
      );

      final d = autorun((reader) {
        final v1 = myObservable1.read(reader);
        final v2 = myObservable2.read(reader);
        log.log('autorun, myObservable1:$v1, myObservable2:$v2');
      });

      expect(log.getAndClearEntries(), [
        'autorun, myObservable1:0, myObservable2:0',
      ]);

      // Doesn't trigger the autorun, because no delta was provided and the value did not change
      myObservable1.set(0, null);

      expect(log.getAndClearEntries(), isEmpty);

      // Triggers the autorun. The value did not change, but a delta value was provided
      myObservable2.set(0, null, (message: 'change1'));

      expect(log.getAndClearEntries(), [
        'autorun, myObservable1:0, myObservable2:0',
      ]);

      d.dispose();
    });

    group('autorun error handling', () {
      test('immediate throw', () {
        final log = Log();

        _reportErrorsTo(log);

        final myObservable = LoggingObservableValue('myObservable', 0, log);

        final d = autorun((reader) {
          myObservable.read(reader);
          throw const _TestError('foobar');
        });

        expect(log.getAndClearEntries(), [
          'myObservable.firstObserverAdded',
          'myObservable.get',
          'error: foobar',
        ]);

        myObservable.set(1, null);

        expect(log.getAndClearEntries(), [
          'myObservable.set (value 1)',
          'myObservable.get',
          'error: foobar',
        ]);

        d.dispose();
      });

      test('late throw', () {
        final log = Log();

        _reportErrorsTo(log);

        final myObservable = LoggingObservableValue('myObservable', 0, log);

        final d = autorun((reader) {
          final value = myObservable.read(reader);
          if (value >= 1) {
            throw const _TestError('foobar');
          }
        });

        expect(log.getAndClearEntries(), [
          'myObservable.firstObserverAdded',
          'myObservable.get',
        ]);

        myObservable.set(1, null);

        expect(log.getAndClearEntries(), [
          'myObservable.set (value 1)',
          'myObservable.get',
          'error: foobar',
        ]);

        myObservable.set(2, null);

        expect(log.getAndClearEntries(), [
          'myObservable.set (value 2)',
          'myObservable.get',
          'error: foobar',
        ]);

        d.dispose();
      });
    });

    test('recomputeInitiallyAndOnChange should work when a dependency sets an observable', () {
      final store = DisposableStore();
      final log = Log();

      final myObservable = LoggingObservableValue('myObservable', 0, log);

      var shouldUpdate = true;

      final myDerived = derived((reader) {
        log.log('myDerived.computed start');

        final val = myObservable.read(reader);

        if (shouldUpdate) {
          shouldUpdate = false;
          myObservable.set(1, null);
        }

        log.log('myDerived.computed end');

        return val;
      });

      expect(log.getAndClearEntries(), isEmpty);

      myDerived.recomputeInitiallyAndOnChange(store, (val) {
        log.log('recomputeInitiallyAndOnChange, myDerived: $val');
      });

      expect(log.getAndClearEntries(), [
        'myDerived.computed start',
        'myObservable.firstObserverAdded',
        'myObservable.get',
        'myObservable.set (value 1)',
        'myDerived.computed end',
        'myDerived.computed start',
        'myObservable.get',
        'myDerived.computed end',
        'recomputeInitiallyAndOnChange, myDerived: 1',
      ]);

      myDerived.get();
      expect(log.getAndClearEntries(), isEmpty);

      store.dispose();
    });

    group('prevent invalid usage', () {
      group('reading outside of compute function', () {
        test('derived', () {
          var fn = () {};

          final obs = ObservableValue(0);
          final d = derived((reader) {
            fn = () {
              obs.read(reader);
            };
            return obs.read(reader);
          });

          final disp = autorun((reader) {
            d.read(reader);
          });

          expect(fn, throwsA(isA<BugIndicatingError>()));

          disp.dispose();
        });

        test('autorun', () {
          var fn = () {};

          final obs = ObservableValue(0);
          final disp = autorun((reader) {
            fn = () {
              obs.read(reader);
            };
            obs.read(reader);
          });

          expect(fn, throwsA(isA<BugIndicatingError>()));

          disp.dispose();
        });
      });
    });

    group('disposableStores', () {
      test('derived with store', () {
        final log = Log();
        final observable1 = ObservableValue(0);

        final computed1 = derived((reader) {
          final value = observable1.read(reader);
          log.log('computed $value');
          reader.store.add(
            toDisposable(() {
              log.log('computed1: $value disposed');
            }),
          );
          return value;
        });

        final a = autorun((reader) {
          log.log('a: ${computed1.read(reader)}');
        });

        expect(log.getAndClearEntries(), ['computed 0', 'a: 0']);

        observable1.set(1, null);

        expect(log.getAndClearEntries(), [
          'computed1: 0 disposed',
          'computed 1',
          'a: 1',
        ]);

        a.dispose();

        expect(log.getAndClearEntries(), ['computed1: 1 disposed']);
      });

      test('derived with delayedStore', () {
        final log = Log();
        final observable1 = ObservableValue(0);

        final computed1 = derived((reader) {
          final value = observable1.read(reader);
          log.log('computed $value');
          reader.delayedStore.add(
            toDisposable(() {
              log.log('computed1: $value disposed');
            }),
          );
          return value;
        });

        final a = autorun((reader) {
          log.log('a: ${computed1.read(reader)}');
        });

        expect(log.getAndClearEntries(), ['computed 0', 'a: 0']);

        observable1.set(1, null);

        expect(log.getAndClearEntries(), [
          'computed 1',
          'computed1: 0 disposed',
          'a: 1',
        ]);

        a.dispose();

        expect(log.getAndClearEntries(), ['computed1: 1 disposed']);
      });
    });

    test('derivedHandleChanges with reportChanges', () {
      final log = Log();

      final signal1 = ObservableSignal<({String message})>(
        debugName: 'signal1',
      );
      final signal2 = ObservableSignal<({String message})>(
        debugName: 'signal2',
      );

      final signal2Derived =
          derivedHandleChanges<void, RecordedChanges, ({String message})>(
            (reader, changeSummary) {
              for (final (observable: _, :change) in changeSummary.changes) {
                final (:message) = change! as ({String message});
                reader.reportChange((message: '$message (derived)'));
              }
            },
            changeTracker: recordChanges([signal2]),
            debugName: 'signal2Derived',
          );

      final d = derivedHandleChanges<void, RecordedChanges, String>((
        r,
        changes,
      ) {
        r.reportChange(
          [
            for (final (:observable, :change) in changes.changes)
              '${observable.debugName}: ${(change! as ({String message})).message}',
          ].join(', '),
        );
      }, changeTracker: recordChanges([signal1, signal2Derived]));

      final disp = runOnChange<void, String>(d, (_, _, changes) {
        log.log('runOnChange $changes');
      });

      expect(log.getAndClearEntries(), isEmpty);

      transaction((tx) {
        signal1.trigger(tx, (message: 'foo'));
        signal2.trigger(tx, (message: 'bar'));
      });

      expect(log.getAndClearEntries(), [
        'runOnChange [signal1: foo, signal2Derived: bar (derived)]',
      ]);

      transaction((tx) {
        signal2.trigger(tx, (message: 'baz'));
      });

      expect(log.getAndClearEntries(), [
        'runOnChange [signal2Derived: baz (derived)]',
      ]);

      disp.dispose();
    });
  });
}

/// Collects the messages of a signal.
class _MessageTracker(final ObservableSignal<({String msg})> _signal)
    implements IChangeTracker<List<String>> {
  // The change summary is used to collect the changes
  @override
  List<String> createChangeSummary(List<String>? previousChangeSummary) => [];

  @override
  bool handleChange(ChangeContext context, List<String> changeSummary) {
    if (context.didChange(_signal)) {
      // We just push the changes into an array
      changeSummary.add((context.change! as ({String msg})).msg);
    }
    return true; // We want to handle the change
  }

  @override
  void beforeUpdate(IReader reader, List<String> changeSummary) {}
}

class const _Token(@override final Event<void> onCancellationRequested)
    implements CancellationToken {
  @override
  bool get isCancellationRequested => false;

  @override
  void throwIfCanceled() {}
}

class const _TestError(final String message) implements Exception {
  @override
  String toString() => message;
}

void _reportErrorsTo(Log log) {
  final previous = errorHandler.unexpectedErrorHandler;
  addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
  errorHandler.unexpectedErrorHandler = (e, _) => log.log('error: $e');
}
