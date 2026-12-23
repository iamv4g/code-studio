// Upstream: src/vs/base/test/common/event.test.ts
import 'dart:async';

import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/base/common/event.dart';
import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:donaco/src/base/common/observable.dart';
import 'package:test/test.dart';

import 'utils.dart';

class _EventCounter {
  int count = 0;

  void reset() => count = 0;

  void onEvent(Object? _) => count += 1;
}

class _Document3 implements IDisposable {
  final Emitter<String> _onDidChange = Emitter();

  Event<String> get onDidChange => _onDidChange.event;

  void setText(String value) {
    //...
    _onDidChange.fire(value);
  }

  @override
  void dispose() => _onDidChange.dispose();
}

class _TestEmitter({
  super.onWillAddFirstListener,
  super.onDidAddFirstListener,
  super.onDidAddListener,
  super.onWillRemoveListener,
  super.onDidRemoveLastListener,
  super.leakWarningThreshold,
  super.leakWarningName,
  super.onListenerError,
}) extends Emitter<void> {
  void setListenerCount(int listenerCount) => size = listenerCount;

  int get listenerCount => size;
}

Future<void> _timeout(int milliseconds) =>
    Future.delayed(Duration(milliseconds: milliseconds));

/// Runs [body] without the warnings it prints.
T _quiet<T>(T Function() body, [List<String>? printed]) => runZoned(
  body,
  zoneSpecification: ZoneSpecification(
    print: (_, _, _, line) => printed?.add(line),
  ),
);

void main() {
  // Our own. It has to be the first test, because the numbers go on in all
  // tests of this file.
  test('emitters without a name are numbered from 1', () {
    final names = <String>[];
    _quiet(() {
      for (var i = 0; i < 20; i++) {
        final emitter = Emitter<void>(
          leakWarningThreshold: 2,
          onListenerError: (error, _) =>
              names.add((error as ListenerLeakError).details.split(' ').first),
        );
        emitter.event.listen((_) {});
        emitter.event.listen((_) {});
      }
    });
    expect(
      [names.first, names[9], names[15], names[19]],
      ['[001]', '[00a]', '[010]', '[014]'],
    );
  });

  // Our own.
  test('listeners are removed in any order while others come', () {
    var random = 1;
    int next(int limit) => (random = random * 48271 % 2147483647) % limit;
    for (var round = 0; round < 50; round++) {
      final emitter = Emitter<void>();
      final listeners = <(int, IDisposable)>[];
      final log = <int>[];
      var id = 0;
      for (var i = 0; i < 60; i++) {
        // First more of them come, then more of them go.
        if (listeners.isEmpty || next(60) > i) {
          final own = id++;
          listeners.add((own, emitter.event.listen((_) => log.add(own))));
        } else {
          final (_, listener) = listeners.removeAt(next(listeners.length));
          listener
            ..dispose()
            ..dispose();
        }
        log.clear();
        emitter.fire(null);
        expect(log, [for (final (id, _) in listeners) id]);
      }
    }
  });

  test('disposing of a listener twice leaves the others', () {
    final emitter = Emitter<void>();
    final log = <String>[];
    // The next listener takes the place of the first, alone and in a list.
    final first = emitter.event.listen((_) => log.add('first'))..dispose();
    final second = emitter.event.listen((_) => log.add('second'));
    first.dispose();
    emitter.fire(null);
    expect(log, ['second']);

    final third = emitter.event.listen((_) => log.add('third'));
    emitter.event.listen((_) => log.add('fourth'));
    second.dispose();
    third.dispose();
    emitter.event.listen((_) => log.add('fifth'));
    second.dispose();
    third.dispose();
    log.clear();
    emitter.fire(null);
    expect(log, ['fourth', 'fifth']);
  });

  test('a listener disposes of others during a delivery', () {
    for (final count in [2, 3, 10]) {
      for (var from = 0; from < count; from++) {
        for (var other = 0; other < count; other++) {
          final emitter = Emitter<void>();
          final log = <int>[];
          final listeners = <IDisposable>[];
          for (var i = 0; i < count; i++) {
            listeners.add(
              emitter.event.listen((_) {
                log.add(i);
                if (i == from) {
                  listeners[other].dispose();
                }
              }),
            );
          }
          emitter.fire(null);
          // One that had no turn yet gets nothing.
          expect(log, [
            for (var i = 0; i < count; i++)
              if (i != other || other <= from) i,
          ]);
          log.clear();
          emitter.fire(null);
          expect(log, [
            for (var i = 0; i < count; i++)
              if (i != other) i,
          ]);
        }
      }
    }
  });

  group('Event utils dispose', () {
    final ds = ensureNoDisposablesAreLeakedInTestSuite();

    late DisposableTracker tracker;

    setUp(() => setDisposableTracker(tracker = DisposableTracker()));

    tearDown(() => setDisposableTracker(null));

    test('no leak with snapshot-utils', () {
      final store = DisposableStore();
      final emitter = ds.add(Emitter<int>());
      final evens = emitter.event.filter((n) => n.isEven, store);
      // snapshot only listens when `evens` is being listened to
      expect(tracker.getTrackedDisposables(), hasLength(1));

      var all = 0;
      final leaked = evens.listen((n) => all += n);
      expect(tracker.getTrackedDisposables(), hasLength(3));

      emitter.dispose();
      store.dispose();
      // leaked is still there
      expect(tracker.getTrackedDisposables(), [same(leaked)]);
      expect(all, 0);
    });

    test('no leak with debounce-util', () {
      final store = DisposableStore();
      final emitter = ds.add(Emitter<int>());
      final debounced = emitter.event.debounce<int>(
        (_, _) => 0,
        disposable: store,
      );
      // debounce only listens when `debounce` is being listened on
      expect(tracker.getTrackedDisposables(), hasLength(1));

      var all = 0;
      final leaked = debounced.listen((n) => all += n);
      expect(tracker.getTrackedDisposables(), hasLength(3));

      emitter.dispose();
      store.dispose();

      // leaked is still there
      expect(tracker.getTrackedDisposables(), [same(leaked)]);
      expect(all, 0);
    });

    test('debounce-util can be disposed without listeners', () {
      final store = DisposableStore();
      final emitter = ds.add(Emitter<int>());
      emitter.event.debounce<int>((_, _) => 0, disposable: store);

      store.dispose();
    });
  });

  group('Event', () {
    final ds = ensureNoDisposablesAreLeakedInTestSuite();

    final counter = _EventCounter();

    setUp(counter.reset);

    test('Emitter plain', () {
      final doc = ds.add(_Document3());

      final subscription = doc.onDidChange.listen(counter.onEvent);

      doc.setText('far');
      doc.setText('boo');

      // unhook listener
      subscription.dispose();
      doc.setText('boo');
      expect(counter.count, 2);
    });

    test('Emitter duplicate functions', () {
      final calls = <String>[];
      void a(String v) => calls.add('a$v');
      void b(String v) => calls.add('b$v');

      final emitter = ds.add(Emitter<String>());

      ds.add(emitter.event.listen(a));
      ds.add(emitter.event.listen(b));
      final s2 = emitter.event.listen(a);

      emitter.fire('1');
      expect(calls, ['a1', 'b1', 'a1']);

      s2.dispose();
      calls.clear();
      emitter.fire('2');
      expect(calls, ['a2', 'b2']);
    });

    test('Emitter, dispose listener during emission', () {
      for (var keepFirstMod = 1; keepFirstMod < 4; keepFirstMod++) {
        final emitter = ds.add(Emitter<void>());
        final calls = <int>[];
        final disposables = <IDisposable>[];
        for (var n = 0; n < 25; n++) {
          disposables.add(
            ds.add(
              emitter.event.listen((_) {
                if (n % keepFirstMod == 0) {
                  disposables[n].dispose();
                }
                calls.add(n);
              }),
            ),
          );
        }

        emitter.fire(null);
        expect(calls, List.generate(25, (n) => n));
      }
    });

    test('Emitter, dispose emitter during emission', () {
      final emitter = ds.add(Emitter<void>());
      final calls = <int>[];
      final disposables = [
        for (var n = 0; n < 25; n++)
          ds.add(
            emitter.event.listen((_) {
              if (n == 10) {
                emitter.dispose();
              }
              calls.add(n);
            }),
          ),
      ];

      emitter.fire(null);
      disposables.disposeAll();
      expect(calls, List.generate(11, (n) => n));
    });

    test('Emitter, shared delivery queue', () {
      final deliveryQueue = EventDeliveryQueue();
      final emitter1 = ds.add(Emitter<int>(deliveryQueue: deliveryQueue));
      final emitter2 = ds.add(Emitter<int>(deliveryQueue: deliveryQueue));

      final calls = <String>[];
      ds.add(
        emitter1.event.listen((d) {
          calls.add('${d}a');
          if (d == 1) {
            emitter2.fire(2);
          }
        }),
      );
      ds.add(emitter1.event.listen((d) => calls.add('${d}b')));

      ds.add(
        emitter2.event.listen((d) {
          calls.add('${d}c');
          emitter1.dispose();
        }),
      );
      ds.add(emitter2.event.listen((d) => calls.add('${d}d')));

      emitter1.fire(1);

      // 1. Check that 2 is not delivered before 1 finishes
      // 2. Check that 2 finishes getting delivered even if one emitter is
      //    disposed
      expect(calls, ['1a', '1b', '2c', '2d']);
    });

    test('Emitter, handles removal during 3', () {
      final args1 = <String>[];
      final args2 = <String>[];
      final emitter = ds.add(Emitter<String>());

      ds.add(emitter.event.listen(args1.add));
      late final IDisposable h;
      h = emitter.event.listen((_) => h.dispose());
      ds.add(emitter.event.listen(args2.add));
      emitter.fire('foo');

      expect(args2, ['foo']);
      expect(args1, ['foo']);
    });

    test('Emitter, handles removal during 2', () {
      final args1 = <String>[];
      final emitter = ds.add(Emitter<String>());

      ds.add(emitter.event.listen(args1.add));
      late final IDisposable h;
      h = emitter.event.listen((_) => h.dispose());
      emitter.fire('foo');

      expect(args1, ['foo']);
    });

    test('Emitter, bucket', () {
      final bucket = <IDisposable>[];
      final doc = ds.add(_Document3());
      final subscription = doc.onDidChange.listen(counter.onEvent);
      bucket.add(subscription);

      doc.setText('far');
      doc.setText('boo');

      // unhook listener
      while (bucket.isNotEmpty) {
        bucket.removeLast().dispose();
      }
      doc.setText('boo');

      // noop
      subscription.dispose();

      doc.setText('boo');
      expect(counter.count, 2);
    });

    test('Emitter, store', () {
      final bucket = ds.add(DisposableStore());
      final doc = ds.add(_Document3());
      final subscription = bucket.add(doc.onDidChange.listen(counter.onEvent));

      doc.setText('far');
      doc.setText('boo');

      // unhook listener
      bucket.clear();
      doc.setText('boo');

      // noop
      subscription.dispose();

      doc.setText('boo');
      expect(counter.count, 2);
    });

    test('onFirstAdd|onLastRemove', () {
      var firstCount = 0;
      var lastCount = 0;
      final a = ds.add(
        Emitter<void>(
          onWillAddFirstListener: () => firstCount += 1,
          onDidRemoveLastListener: () => lastCount += 1,
        ),
      );

      expect(firstCount, 0);
      expect(lastCount, 0);

      var subscription1 = ds.add(a.event.listen((_) {}));
      final subscription2 = ds.add(a.event.listen((_) {}));
      expect(firstCount, 1);
      expect(lastCount, 0);

      subscription1.dispose();
      expect(firstCount, 1);
      expect(lastCount, 0);

      subscription2.dispose();
      expect(firstCount, 1);
      expect(lastCount, 1);

      subscription1 = ds.add(a.event.listen((_) {}));
      expect(firstCount, 2);
      expect(lastCount, 1);
    });

    test('onDidAddListener', () {
      var count = 0;
      final a = ds.add(Emitter<void>(onDidAddListener: () => count += 1));

      expect(count, 0);

      var subscription = ds.add(a.event.listen((_) {}));
      expect(count, 1);

      subscription.dispose();
      expect(count, 1);

      subscription = ds.add(a.event.listen((_) {}));
      expect(count, 2);

      subscription.dispose();
      expect(count, 2);
    });

    test('onWillRemoveListener', () {
      var count = 0;
      final a = ds.add(Emitter<void>(onWillRemoveListener: () => count += 1));

      expect(count, 0);

      var subscription = ds.add(a.event.listen((_) {}));
      expect(count, 0);

      subscription.dispose();
      expect(count, 1);

      subscription = ds.add(a.event.listen((_) {}));
      expect(count, 1);
    });

    test('throwingListener', () {
      final origErrorHandler = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (_, _) {};

      try {
        final a = ds.add(Emitter<void>());
        var hit = false;
        ds.add(a.event.listen((_) => throw _Nine()));
        ds.add(a.event.listen((_) => hit = true));
        a.fire(null);
        expect(hit, isTrue);
      } finally {
        errorHandler.unexpectedErrorHandler = origErrorHandler;
      }
    });

    test('throwingListener (custom handler)', () {
      final allError = <Object>[];

      final a = ds.add(
        Emitter<void>(onListenerError: (e, _) => allError.add(e)),
      );
      var hit = false;
      ds.add(a.event.listen((_) => throw _Nine()));
      ds.add(a.event.listen((_) => hit = true));
      a.fire(null);
      expect(hit, isTrue);
      expect(allError, [isA<_Nine>()]);
    });

    test('throw ListenerLeakError', () {
      final store = DisposableStore();
      final allError = <Object>[];

      final a = ds.add(
        Emitter<void>(
          onListenerError: (e, _) => allError.add(e),
          leakWarningThreshold: 3,
        ),
      );

      _quiet(() {
        for (var i = 0; i < 11; i++) {
          store.add(a.event.listen((_) {}));
        }
      });

      expect(allError, hasLength(5));
      final rest = allError.removeLast();
      expect(rest, isA<ListenerRefusalError>());

      for (final item in allError) {
        expect(item, isA<ListenerLeakError>());
      }

      store.dispose();
    });

    test('Emitter leak warnings track only active listener stacks', () {
      final errors = <ListenerLeakError>[];
      final emitter = ds.add(
        _TestEmitter(
          leakWarningThreshold: 3,
          leakWarningName: 'test',
          onListenerError: (error, _) => errors.add(error as ListenerLeakError),
        ),
      );

      IDisposable addStackAListener() => emitter.event.listen((_) {});
      IDisposable addStackBListener() => emitter.event.listen((_) {});
      IDisposable addStackCListener() => emitter.event.listen((_) {});

      _quiet(() {
        emitter.setListenerCount(2);
        final stackAListeners = [
          for (var i = 0; i < 3; i++) addStackAListener(),
        ];
        stackAListeners[0].dispose();
        final stackBListener = addStackBListener();
        final stackCListener = addStackCListener();

        stackAListeners.skip(1).disposeAll();
        stackBListener.dispose();
        stackCListener.dispose();
        emitter.setListenerCount(10);
        emitter.event.listen((_) {});
      });

      expect(
        [
          for (final error in errors)
            (
              isRefusal: error is ListenerRefusalError,
              details: error.details,
              hasUnknownStack: '${error.stackTrace}' == 'UNKNOWN stack',
            ),
        ],
        [
          (
            isRefusal: false,
            details: '[test] potential listener LEAK detected, having 3 listeners already. MOST frequent listener (1):',
            hasUnknownStack: false,
          ),
          (
            isRefusal: false,
            details: '[test] potential listener LEAK detected, having 5 listeners already. MOST frequent listener (3):',
            hasUnknownStack: false,
          ),
          (
            isRefusal: false,
            details: '[test] potential listener LEAK detected, having 6 listeners already. MOST frequent listener (2):',
            hasUnknownStack: false,
          ),
          (
            isRefusal: true,
            details: '[test] REFUSES to accept new listeners because it exceeded its threshold by far (10 vs 3). HINT: Stack shows most frequent listener (-1-times)',
            hasUnknownStack: true,
          ),
        ],
      );
    });

    test('not in upstream: a listener is not counted while it is removed', () {
      final counts = <String>[];
      void Function()? onWillRemove;
      final emitter = ds.add(
        Emitter<void>(
          leakWarningThreshold: 2,
          onListenerError: (error, _) => counts.add(
            (error as ListenerLeakError).details.split('listener ').last,
          ),
          onWillRemoveListener: () => onWillRemove?.call(),
        ),
      );
      _quiet(() {
        // The last two have the same stack.
        final listeners = [
          for (var i = 0; i < 3; i++) ds.add(emitter.event.listen((_) {})),
        ];
        onWillRemove = () {
          onWillRemove = null;
          ds.add(emitter.event.listen((_) {}));
        };
        listeners.last.dispose();
      });
      expect(counts, ['(1):', '(2):', '(1):']);
    });

    test('Emitter lazily generates stable names for unnamed leak warnings', () {
      final errors = <Object>[];
      final listeners = ds.add(DisposableStore());
      final restoreThreshold = setGlobalLeakWarningThreshold(3);
      try {
        final first = ds.add(
          Emitter<void>(onListenerError: (error, _) => errors.add(error)),
        );
        final second = ds.add(
          Emitter<void>(onListenerError: (error, _) => errors.add(error)),
        );
        // Upstream looks at the private field of the name.
        expect(
          [first.hasLeakageMonitor, second.hasLeakageMonitor],
          [false, false],
        );
        restoreThreshold.dispose();

        _quiet(() {
          for (var i = 0; i < 5; i++) {
            listeners.add(first.event.listen((_) {}));
          }
          for (var i = 0; i < 3; i++) {
            listeners.add(second.event.listen((_) {}));
          }
        });

        final id = RegExp(r'^\[([0-9a-f]{3,})\]');
        final names = [
          for (final error in errors.cast<ListenerLeakError>())
            id.firstMatch(error.details)?[1],
        ];
        expect(names, [isNotNull, names[0], isNot(names[0])]);
      } finally {
        listeners.dispose();
        restoreThreshold.dispose();
      }
    });

    test(
      'Emitter captures global leak warning configuration at construction',
      () {
        final errors = <ListenerLeakError>[];
        void onError(Object error, StackTrace _) =>
            errors.add(error as ListenerLeakError);
        var restoreThreshold = setGlobalLeakWarningThreshold(3);
        try {
          final monitoredEmitter = ds.add(
            Emitter<void>(
              leakWarningName: 'captured',
              onListenerError: onError,
            ),
          );
          restoreThreshold.dispose();

          final unmonitoredEmitter = ds.add(
            Emitter<void>(onListenerError: onError),
          );
          restoreThreshold = setGlobalLeakWarningThreshold(3);
          final listeners = ds.add(DisposableStore());
          final monitorAllocation = [monitoredEmitter.hasLeakageMonitor];
          _quiet(() {
            for (var i = 0; i < 3; i++) {
              listeners.add(monitoredEmitter.event.listen((_) {}));
              listeners.add(unmonitoredEmitter.event.listen((_) {}));
              monitorAllocation.add(monitoredEmitter.hasLeakageMonitor);
            }
          });

          expect(
            [for (final error in errors) error.message],
            ['[captured] potential listener LEAK detected, dominated'],
          );
          expect(monitorAllocation, [false, false, true, true]);
          expect(unmonitoredEmitter.hasLeakageMonitor, isFalse);
        } finally {
          restoreThreshold.dispose();
        }
      },
    );

    test('reusing event function and context', () {
      var counter = 0;
      void listener(void _) => counter += 1;

      final emitter = ds.add(Emitter<void>());
      final reg1 = emitter.event.listen(listener);
      final reg2 = emitter.event.listen(listener);

      emitter.fire(null);
      expect(counter, 2);

      reg1.dispose();
      emitter.fire(null);
      expect(counter, 3);

      reg2.dispose();
      emitter.fire(null);
      expect(counter, 3);
    });

    test('Emitter - In Order Delivery', () {
      final a = ds.add(Emitter<String>());
      final listener2Events = <String>[];
      ds.add(
        a.event.listen((event) {
          if (event == 'e1') {
            a.fire('e2');
            // assert that all events are delivered at this point
            expect(listener2Events, ['e1', 'e2']);
          }
        }),
      );
      ds.add(a.event.listen(listener2Events.add));
      a.fire('e1');

      // assert that all events are delivered in order
      expect(listener2Events, ['e1', 'e2']);
    });

    test('Emitter, - In Order Delivery 3x', () {
      final a = ds.add(Emitter<String>());
      final listener2Events = <String>[];
      ds.add(
        a.event.listen((event) {
          if (event == 'e2') {
            a.fire('e3');
            // assert that all events are delivered at this point
            expect(listener2Events, ['e1', 'e2', 'e3']);
          }
        }),
      );
      ds.add(
        a.event.listen((event) {
          if (event == 'e1') {
            a.fire('e2');
            // assert that all events are delivered at this point
            expect(listener2Events, ['e1', 'e2', 'e3']);
          }
        }),
      );
      ds.add(a.event.listen(listener2Events.add));
      a.fire('e1');

      // assert that all events are delivered in order
      expect(listener2Events, ['e1', 'e2', 'e3']);
    });
  });

  group('PausableEmitter', () {
    final ds = ensureNoDisposablesAreLeakedInTestSuite();

    test('basic', () {
      final data = <int>[];
      final emitter = ds.add(PauseableEmitter<int>());

      ds.add(emitter.event.listen(data.add));
      emitter.fire(1);
      emitter.fire(2);

      expect(data, [1, 2]);
    });

    test('pause/resume - no merge', () {
      final data = <int>[];
      final emitter = ds.add(PauseableEmitter<int>());

      ds.add(emitter.event.listen(data.add));
      emitter.fire(1);
      emitter.fire(2);
      expect(data, [1, 2]);

      emitter.pause();
      emitter.fire(3);
      emitter.fire(4);
      expect(data, [1, 2]);

      emitter.resume();
      expect(data, [1, 2, 3, 4]);
      emitter.fire(5);
      expect(data, [1, 2, 3, 4, 5]);
    });

    test('pause/resume - merge', () {
      final data = <int>[];
      final emitter = ds.add(
        PauseableEmitter<int>(merge: (a) => a.fold(0, (p, c) => p + c)),
      );

      ds.add(emitter.event.listen(data.add));
      emitter.fire(1);
      emitter.fire(2);
      expect(data, [1, 2]);

      emitter.pause();
      emitter.fire(3);
      emitter.fire(4);
      expect(data, [1, 2]);

      emitter.resume();
      expect(data, [1, 2, 7]);

      emitter.fire(5);
      expect(data, [1, 2, 7, 5]);
    });

    test('double pause/resume', () {
      final data = <int>[];
      final emitter = ds.add(PauseableEmitter<int>());

      ds.add(emitter.event.listen(data.add));
      emitter.fire(1);
      emitter.fire(2);
      expect(data, [1, 2]);

      emitter.pause();
      emitter.pause();
      emitter.fire(3);
      emitter.fire(4);
      expect(data, [1, 2]);

      emitter.resume();
      expect(data, [1, 2]);

      emitter.resume();
      expect(data, [1, 2, 3, 4]);

      emitter.resume();
      expect(data, [1, 2, 3, 4]);
    });

    test('resume, no pause', () {
      final data = <int>[];
      final emitter = ds.add(PauseableEmitter<int>());

      ds.add(emitter.event.listen(data.add));
      emitter.fire(1);
      emitter.fire(2);
      expect(data, [1, 2]);

      emitter.resume();
      emitter.fire(3);
      expect(data, [1, 2, 3]);
    });

    test('nested pause', () {
      final data = <int>[];
      final emitter = ds.add(PauseableEmitter<int>());

      var once = true;
      ds.add(
        emitter.event.listen((e) {
          data.add(e);

          if (once) {
            emitter.pause();
            once = false;
          }
        }),
      );
      ds.add(emitter.event.listen(data.add));

      emitter.pause();
      emitter.fire(1);
      emitter.fire(2);
      expect(data, isEmpty);

      emitter.resume();
      expect(data, [1, 1]); // paused after first event

      emitter.resume();
      expect(data, [1, 1, 2, 2]); // remaining event delivered

      emitter.fire(3);
      expect(data, [1, 1, 2, 2, 3, 3]);
    });

    test('empty pause with merge', () {
      final data = <int>[];
      final emitter = ds.add(PauseableEmitter<int>(merge: (a) => a[0]));
      ds.add(emitter.event.listen((_) => data.add(1)));

      emitter.pause();
      emitter.resume();
      expect(data, isEmpty);
    });
  });

  group('Event utils - ensureNoDisposablesAreLeakedInTestSuite', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('fromObservable', () {
      final obs = ObservableValue(12);
      final event = Event.fromObservable(obs);

      final values = <int>[];
      final d = event.listen(values.add);

      obs
        ..set(3, null)
        ..set(13, null)
        ..set(3, null)
        ..set(33, null)
        ..set(1, null);

      transaction((tx) {
        obs
          ..set(334, tx)
          ..set(99, tx);
      });

      expect(values, [3, 13, 3, 33, 1, 99]);
      d.dispose();
    });
  });

  group('Event utils', () {
    final ds = ensureNoDisposablesAreLeakedInTestSuite();

    test('once', () {
      final emitter = ds.add(Emitter<void>());

      var counter1 = 0;
      var counter2 = 0;
      var counter3 = 0;

      final listener1 = emitter.event.listen((_) => counter1++);
      final listener2 = emitter.event.once().listen((_) => counter2++);
      final listener3 = emitter.event.once().listen((_) => counter3++);

      expect(counter1, 0);
      expect(counter2, 0);
      expect(counter3, 0);

      listener3.dispose();
      emitter.fire(null);
      expect(counter1, 1);
      expect(counter2, 1);
      expect(counter3, 0);

      emitter.fire(null);
      expect(counter1, 2);
      expect(counter2, 1);
      expect(counter3, 0);

      listener1.dispose();
      listener2.dispose();
    });

    test('dispose is reentrant', () {
      late final Emitter<int> emitter;
      emitter = ds.add(
        Emitter(onDidRemoveLastListener: () => emitter.dispose()),
      );

      emitter.event.listen((_) {}).dispose(); // should not crash
    });

    group('debounce', () {
      List<String> collect(List<String>? prev, String cur) {
        if (prev == null) {
          return [cur];
        }
        if (!prev.contains(cur)) {
          prev.add(cur);
        }
        return prev;
      }

      Future<void> expectTwoDeliveries(Duration? delay) {
        final doc = ds.add(_Document3());

        final onDocDidChange = doc.onDidChange.debounce(collect, delay: delay);

        final done = Completer<void>();
        var count = 0;

        ds.add(
          onDocDidChange.listen((keys) {
            count++;
            if (count == 1) {
              doc.setText('4');
              expect(keys, ['1', '2', '3']);
            } else if (count == 2) {
              expect(keys, ['4']);
              done.complete();
            }
          }),
        );

        doc.setText('1');
        doc.setText('2');
        doc.setText('3');
        expect(count, 0);
        return done.future;
      }

      test(
        'simple',
        () => expectTwoDeliveries(const Duration(milliseconds: 10)),
      );

      test('microtask', () => expectTwoDeliveries(null));

      test('leading', () async {
        final emitter = ds.add(Emitter<void>());
        final debounced = emitter.event.debounce<void>(
          (_, _) {},
          delay: .zero,
          leading: true,
        );

        var calls = 0;
        ds.add(debounced.listen((_) => calls++));

        // If the source event is fired once, the debounced (on the leading
        // edge) event should be fired only once
        emitter.fire(null);

        await _timeout(1);
        expect(calls, 1);
      });

      test('leading (2)', () async {
        final emitter = ds.add(Emitter<void>());
        final debounced = emitter.event.debounce<void>(
          (_, _) {},
          delay: .zero,
          leading: true,
        );

        var calls = 0;
        ds.add(debounced.listen((_) => calls++));

        // If the source event is fired multiple times, the debounced (on the
        // leading edge) event should be fired twice
        emitter.fire(null);
        emitter.fire(null);
        emitter.fire(null);
        await _timeout(1);
        expect(calls, 2);
      });

      int countEvents(int? last, int event) => last == null ? 1 : last + 1;

      test('leading reset', () async {
        final emitter = ds.add(Emitter<int>());
        final debounced = emitter.event.debounce(
          countEvents,
          delay: .zero,
          leading: true,
        );

        final calls = <int>[];
        ds.add(debounced.listen(calls.add));

        emitter.fire(1);
        emitter.fire(1);

        await _timeout(1);
        expect(calls, [1, 1]);
      });

      test('should not flush events when a listener is disposed', () async {
        final emitter = ds.add(Emitter<int>());
        final debounced = emitter.event.debounce(countEvents, delay: .zero);

        final calls = <int>[];
        final listener = ds.add(debounced.listen(calls.add));

        emitter.fire(1);
        listener.dispose();

        emitter.fire(1);

        await _timeout(1);
        expect(calls, isEmpty);
      });

      test('flushOnListenerRemove - should flush events when a listener is disposed', () async {
        final emitter = ds.add(Emitter<int>());
        final debounced = emitter.event.debounce(
          countEvents,
          delay: .zero,
          flushOnListenerRemove: true,
        );

        final calls = <int>[];
        final listener = ds.add(debounced.listen(calls.add));

        emitter.fire(1);
        listener.dispose();

        emitter.fire(1);

        await _timeout(1);
        expect(
          calls,
          [1],
          reason: 'should fire with the first event, not the second (after listener dispose)',
        );
      });

      test('should flush events when the emitter is disposed', () async {
        final emitter = ds.add(Emitter<int>());
        final debounced = emitter.event.debounce(countEvents, delay: .zero);

        final calls = <int>[];
        ds.add(debounced.listen(calls.add));

        emitter.fire(1);
        emitter.dispose();

        await _timeout(1);
        expect(calls, [1]);
      });
    });

    test('issue #230401', () {
      var count = 0;
      final emitter = ds.add(Emitter<void>());
      final disposables = ds.add(DisposableStore());
      ds.add(
        emitter.event.listen((_) {
          count++;
          disposables.add(emitter.event.listen((_) => count++));
          disposables.add(emitter.event.listen((_) => count++));
          disposables.clear();
        }),
      );
      ds.add(emitter.event.listen((_) => count++));
      emitter.fire(null);
      expect(count, 2);
    });

    group('chain2', () {
      late Emitter<int> em;
      late List<int> calls;

      setUp(() {
        em = ds.add(Emitter());
        calls = [];
      });

      test('maps', () {
        final ev = em.event.chain((chain) => chain.map((v) => v * 2));
        ds.add(ev.listen(calls.add));
        em.fire(1);
        em.fire(2);
        em.fire(3);
        expect(calls, [2, 4, 6]);
      });

      test('filters', () {
        final ev = em.event.chain((chain) => chain.filter((v) => v.isEven));
        ds.add(ev.listen(calls.add));
        em.fire(1);
        em.fire(2);
        em.fire(3);
        em.fire(4);
        expect(calls, [2, 4]);
      });

      test('reduces', () {
        final ev = em.event.chain(
          (chain) => chain.reduce<int>((acc, v) => acc! + v, 0),
        );
        ds.add(ev.listen(calls.add));
        em.fire(1);
        em.fire(2);
        em.fire(3);
        em.fire(4);
        expect(calls, [1, 3, 6, 10]);
      });

      test('latches', () {
        final ev = em.event.chain((chain) => chain.latch());
        ds.add(ev.listen(calls.add));
        em.fire(1);
        em.fire(1);
        em.fire(2);
        em.fire(2);
        em.fire(3);
        em.fire(3);
        em.fire(1);
        expect(calls, [1, 2, 3, 1]);
      });

      test('does everything', () {
        final ev = em.event.chain(
          (chain) => chain
              .filter((v) => v.isEven)
              .map((v) => v * 2)
              .reduce<int>((acc, v) => acc! + v, 0)
              .latch(),
        );

        ds.add(ev.listen(calls.add));
        em.fire(1);
        em.fire(2);
        em.fire(3);
        em.fire(4);
        em.fire(0);
        expect(calls, [4, 12]);
      });
    });
  });

  // The tests below are our own.

  group('Event, more', () {
    final ds = ensureNoDisposablesAreLeakedInTestSuite();

    test('none has no listeners', () {
      const Event<int> event = Event.none;
      expect(event.listen((_) => fail('called')), same(Disposable.none));
    });

    test('any tells about each of its events', () {
      final numbers = ds.add(Emitter<int>());
      final texts = ds.add(Emitter<String>());
      final log = <Object?>[];
      final listener = Event<Object>.any([numbers.event, texts.event])
          .listen(log.add);
      numbers.fire(1);
      texts.fire('a');
      expect(log, [1, 'a']);

      listener.dispose();
      expect([numbers.hasListeners, texts.hasListeners], [false, false]);
    });

    test('once works with an event that fires while it is listened to', () {
      final log = <int>[];
      var disposed = 0;
      final event = Event<int>((listener) {
        listener(1);
        listener(2);
        return toDisposable(() => disposed++);
      });
      event.once().listen(log.add);
      expect(log, [1]);
      expect(disposed, 1);
    });

    test('filter listens only while it has listeners', () {
      var added = 0;
      final emitter = ds.add(Emitter<int>(onDidAddListener: () => added++));
      final event = emitter.event.filter((n) => n > 1);
      expect(emitter.hasListeners, isFalse);
      final log = <int>[];
      final listeners = [event.listen(log.add), event.listen(log.add)];
      expect(added, 1);
      emitter.fire(1);
      emitter.fire(2);
      expect(log, [2, 2]);
      listeners.disposeAll();
      expect(emitter.hasListeners, isFalse);
    });

    test('runAndSubscribe starts with the initial value', () {
      final emitter = ds.add(Emitter<int>());
      final log = <int?>[];
      ds.add(emitter.event.runAndSubscribe(log.add));
      ds.add(emitter.event.runAndSubscribe(log.add, 5));
      emitter.fire(1);
      expect(log, [null, 5, 1, 1]);
    });

    test('a debounced event waits 100 ms by default', () async {
      final emitter = ds.add(Emitter<int>());
      final watch = Stopwatch()..start();
      final done = Completer<int>();
      ds.add(emitter.event.debounce<int>((_, e) => e).listen(done.complete));
      emitter.fire(1);
      expect(await done.future, 1);
      // A timer of a browser may be a little early.
      expect(watch.elapsedMilliseconds, inInclusiveRange(95, 5000));
    });

    test('a leading event that causes another one', () async {
      final emitter = ds.add(Emitter<int>());
      final log = <int>[];
      ds.add(
        emitter.event
            .debounce<int>((_, e) => e, delay: .zero, leading: true)
            .listen((e) {
              log.add(e);
              if (e < 3) emitter.fire(e + 1);
            }),
      );
      emitter.fire(1);
      expect(log, [1, 2, 3]);
      await _timeout(1);
      // Upstream calls the listener with `undefined` here.
      expect(log, [1, 2, 3]);

      // The count starts again.
      emitter.fire(4);
      await _timeout(1);
      expect(log, [1, 2, 3, 4]);
    });

    test('a debounced event warns about leaks', () {
      final emitter = ds.add(Emitter<int>());
      final event = emitter.event.debounce<int>(
        (_, e) => e,
        leakWarningThreshold: 2,
      );
      final printed = <String>[];
      final previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (_, _) {};
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
      _quiet(() {
        ds.add(event.listen((_) {}));
        expect(printed, isEmpty);
        ds.add(event.listen((_) {}));
      }, printed);
      expect(printed.single, contains('potential listener LEAK detected'));
    });

    test('each listener of a chain has a state of its own', () {
      final emitter = ds.add(Emitter<int>());
      final event = emitter.event.chain(
        (chain) => chain.reduce<int>((last, e) => (last ?? 10) + e),
      );
      final log = <int>[];
      ds.add(event.listen(log.add));
      emitter.fire(1);
      ds.add(event.listen(log.add));
      emitter.fire(1);
      expect(log, [11, 12, 11]);
    });

    test('latch compares values and the identity of objects', () {
      List<Object?> latched(List<Object?> values) {
        final emitter = Emitter<Object?>();
        final log = <Object?>[];
        final seen = <Object?>[];
        final listener = emitter.event
            .chain((chain) => chain.latch().forEach(seen.add))
            .listen(log.add);
        values.forEach(emitter.fire);
        listener.dispose();
        emitter.dispose();
        expect(seen, log);
        return log;
      }

      final list = <int>[1];
      final one = list.single;
      expect(latched([null, null, list, list]), [null, list]);
      expect(latched([const Duration(days: 1), Duration(days: one)]), [
        const Duration(days: 1),
        const Duration(days: 1),
      ]);
      expect(latched([1, 1, 1.5, 1.5]), [1, 1.5]);
      expect(latched(['ab', String.fromCharCodes('ab'.codeUnits)]), ['ab']);
    });
  });

  group('Emitter, more', () {
    test('tells its callbacks the state in the order of upstream', () {
      final log = <String>[];
      late final _TestEmitter emitter;
      void note(String name) => log.add('$name ${emitter.listenerCount}');
      emitter = _TestEmitter(
        onWillAddFirstListener: () => note('will add first'),
        onDidAddFirstListener: () => note('did add first'),
        onDidAddListener: () => note('did add'),
        onWillRemoveListener: () => note('will remove'),
        onDidRemoveLastListener: () => note('did remove last'),
      );
      final first = emitter.event.listen((_) {});
      final second = emitter.event.listen((_) {});
      first.dispose();
      second.dispose();
      emitter.dispose();
      emitter.dispose();
      expect(log, [
        'will add first 0',
        'did add first 0',
        'did add 0',
        'did add 1',
        'will remove 2',
        'will remove 1',
        'did remove last 1',
        'did remove last 0',
      ]);
    });

    test('has no listeners after dispose', () {
      final emitter = Emitter<int>();
      final listener = emitter.event.listen((_) => fail('called'));
      emitter.dispose();
      expect(emitter.hasListeners, isFalse);
      emitter.fire(1);
      listener.dispose();
      expect(emitter.event.listen((_) {}), same(Disposable.none));
    });

    test('passes the stack trace of an error on', () {
      final trace = StackTrace.fromString('the trace');
      final traces = <StackTrace>[];
      final emitter = Emitter<int>(onListenerError: (_, t) => traces.add(t));
      emitter.event.listen((_) => Error.throwWithStackTrace(_Nine(), trace));
      emitter.fire(1);
      expect('${traces.single}', contains('the trace'));
    });

    test('can fire after its last listener left during a delivery', () {
      final errors = <Object>[];
      final log = <int>[];
      final emitter = Emitter<int>(onListenerError: (e, _) => errors.add(e));
      emitter.event.listen((_) {}).dispose();
      late final IDisposable listener;
      listener = emitter.event.listen((e) {
        log.add(e);
        listener.dispose();
        emitter.fire(e + 1);
      });
      // So that it has a list of listeners.
      emitter.event.listen((_) {}).dispose();
      emitter.fire(1);
      expect(errors, isEmpty);
      expect(log, [1]);
    });

    test('a queue serves emitters of different types', () {
      final queue = EventDeliveryQueue();
      final numbers = Emitter<int>(deliveryQueue: queue);
      final texts = Emitter<String>(deliveryQueue: queue);
      final log = <Object>[];
      numbers.event.listen((e) => texts.fire('text $e'));
      numbers.event.listen(log.add);
      texts.event.listen(log.add);
      texts.event.listen(log.add);
      numbers.fire(1);
      expect(log, [1, 'text 1', 'text 1']);
    });

    test('the errors of a leak say what is wrong', () {
      final errors = <ListenerLeakError>[];
      final printed = <String>[];
      final emitter = _TestEmitter(
        leakWarningThreshold: 2,
        leakWarningName: 'name',
        onListenerError: (error, trace) {
          errors.add(error as ListenerLeakError);
          expect(trace, same(error.stackTrace));
        },
      );
      _quiet(() {
        for (var i = 0; i < 6; i++) {
          emitter.event.listen((_) {});
        }
      }, printed);
      expect(emitter.listenerCount, 5);
      expect(
        [for (final error in errors) error.listenerCount],
        [2, 3, 4, 5, 5],
      );
      expect(errors.first.kind, ListenerLeakKind.dominated);
      expect('${errors.first}', startsWith('ListenerLeakError: [name] pot'));
      expect('${errors.last}', startsWith('ListenerRefusalError: [name] pot'));
      expect(
        '${errors.first.stackTrace}',
        // The frames of a release build have other names.
        isNotEmpty,
      );
      expect(printed, hasLength(5));
      expect(printed.last, contains('REFUSES to accept new listeners'));
    });

    test('a name that looks generated is left out of the message', () {
      final messages = <String>[];
      for (final name in ['Ab1', 'xyz', null]) {
        final emitter = Emitter<void>(
          leakWarningThreshold: 1,
          leakWarningName: name,
          onListenerError: (error, _) =>
              messages.add((error as ListenerLeakError).message),
        );
        _quiet(() {
          emitter.event.listen((_) {});
          emitter.event.listen((_) {});
        });
      }
      expect(messages, [
        'potential listener LEAK detected, dominated',
        '[xyz] potential listener LEAK detected, dominated',
        'potential listener LEAK detected, dominated',
      ]);
    });

    test('a listener that few others share a place with is popular', () {
      expect(ListenerLeakKind.of(3, 10), ListenerLeakKind.popular);
      expect(ListenerLeakKind.of(31, 100), ListenerLeakKind.dominated);
    });

    test('a threshold of 0 counts only with a global one', () {
      final errors = <Object>[];
      Emitter<void> create() => Emitter(
        leakWarningThreshold: 0,
        onListenerError: (error, _) => errors.add(error),
      );
      void listenTwice(Emitter<void> emitter) => _quiet(() {
        emitter.event.listen((_) {});
        emitter.event.listen((_) {});
      });

      listenTwice(create());
      expect(errors, isEmpty);
      final restore = setGlobalLeakWarningThreshold(1);
      listenTwice(create());
      restore.dispose();
      expect(errors, [isA<ListenerRefusalError>()]);
    });
  });

  group('PauseableEmitter, more', () {
    test('forgets events without listeners', () {
      final emitter = PauseableEmitter<int>()
        ..pause()
        ..fire(1);
      expect(emitter.isPaused, isTrue);
      emitter.event.listen((_) => fail('called'));
      emitter.resume();
      expect(emitter.isPaused, isFalse);
    });

    test('merges what is fired while it delivers later', () {
      final log = <int>[];
      final emitter = PauseableEmitter<int>(
        merge: (events) => events.reduce((a, b) => a + b),
      );
      emitter.event.listen((e) {
        log.add(e);
        if (e == 3) {
          emitter.pause();
          emitter.fire(10);
          emitter.fire(20);
        }
      });
      emitter.pause();
      emitter.fire(1);
      emitter.fire(2);
      emitter.resume();
      expect(log, [3]);
      emitter.resume();
      expect(log, [3, 30]);
    });
  });

  group('Emitter, listeners that change in unusual moments', () {
    test('a new single listener gets nothing of the delivery before', () {
      final log = <String>[];
      final emitter = Emitter<int>();
      final listeners = <IDisposable>[];
      listeners
        ..add(
          emitter.event.listen((e) {
            log.add('a$e');
            if (e == 1) {
              listeners.disposeAll();
              emitter.event.listen((e) => log.add('c$e'));
              emitter.fire(2);
            }
          }),
        )
        ..add(emitter.event.listen((e) => log.add('b$e')));
      emitter.fire(1);
      expect(log, ['a1', 'c2']);
    });

    test('an error handler that throws does not break a shared queue', () {
      final log = <String>[];
      final queue = EventDeliveryQueue();
      final first = Emitter<int>(deliveryQueue: queue);
      final second = Emitter<int>(
        deliveryQueue: queue,
        onListenerError: (error, _) => throw error,
      );
      first.event.listen((e) {
        log.add('a$e');
        if (e == 1) {
          try {
            second.fire(5);
          } on _Nine {
            log.add('thrown');
          }
        }
      });
      first.event.listen((e) => log.add('b$e'));
      second.event.listen((_) => throw _Nine());
      for (var i = 0; i < 4; i++) {
        second.event.listen((e) => log.add('$i-$e'));
      }
      first.fire(1);
      // As in upstream, the delivery goes on with the value of the other
      // emitter, and past the end of its own listeners.
      expect(log, ['a1', 'b1', 'thrown', 'b5']);
      first.fire(2);
      expect(log.skip(4), ['a2', 'b2']);
    });

    test('a listener removed after such an error costs no other its event', () {
      final log = <String>[];
      final queue = EventDeliveryQueue();
      final first = Emitter<int>(deliveryQueue: queue);
      final second = Emitter<int>(
        deliveryQueue: queue,
        onListenerError: (error, _) => throw error,
      );
      late final IDisposable a;
      a = first.event.listen((e) {
        log.add('a$e');
        try {
          second.fire(2);
        } on _Nine {
          // The queue still belongs to the second one.
        }
        a.dispose();
      });
      for (final name in ['b', 'c', 'd', 'e']) {
        first.event.listen((e) => log.add('$name$e'));
      }
      second.event.listen((_) => throw _Nine());
      for (var i = 0; i < 4; i++) {
        second.event.listen((_) {});
      }
      first.fire(1);
      expect(log.join(' '), 'a1 b1 c1 d1 e1 b2 c2 d2 e2');
    });

    test('the first listener replaces those that its callback adds', () {
      final log = <String>[];
      var didAdd = false;
      late final Emitter<int> emitter;
      emitter = Emitter(
        onWillAddFirstListener: () {
          if (!didAdd) {
            didAdd = true;
            emitter.event.listen((e) => log.add('x$e'));
            emitter.event.listen((e) => log.add('y$e'));
          }
        },
      );
      emitter.event.listen((e) => log.add('o$e'));
      emitter.fire(1);
      emitter.event.listen((e) => log.add('p$e'));
      emitter.fire(2);
      expect(log, ['o1', 'o2', 'p2']);
    });

    test('a listener that its emitter forgot cannot be removed', () {
      final forgotten = <IDisposable>[];
      final log = <String>[];
      var didAdd = false;
      late final Emitter<int> emitter;
      emitter = Emitter(
        onWillAddFirstListener: () {
          if (!didAdd) {
            didAdd = true;
            for (var i = 0; i < 4; i++) {
              forgotten.add(emitter.event.listen((_) => log.add('forgotten')));
            }
          }
        },
      );
      emitter.event.listen((e) => log.add('o$e'));
      emitter.event.listen((e) => log.add('p$e'));
      // They had the places 0 to 3 of a list, which now has 2.
      for (final listener in forgotten) {
        expect(
          listener.dispose,
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              'Attempted to dispose unknown listener',
            ),
          ),
        );
      }
      emitter.fire(1);
      expect(log, ['o1', 'p1']);
    });

    test('a pauseable emitter fires with a size below zero', () {
      final log = <int>[];
      final added = <IDisposable>[];
      late final PauseableEmitter<int> emitter;
      emitter = PauseableEmitter(
        onDidRemoveLastListener: () {
          for (var i = 0; i < 3; i++) {
            added.add(emitter.event.listen(log.add));
          }
        },
      );
      emitter.event.listen((_) {}).dispose();
      added.first.dispose();
      expect(emitter.hasListeners, isFalse);
      emitter.fire(1);
      expect(log, [1, 1]);
    });
  });

  test('latch compares with the event before, also one it left out', () {
    final log = <int>[];
    final emitter = Emitter<int>();
    emitter.event
        .chain((chain) => chain.latch((a, b) => (a - b).abs() <= 1))
        .listen(log.add);
    [1, 2, 3, 5, 4, 1].forEach(emitter.fire);
    expect(log, [1, 5, 1]);
  });

  test('Event.any keeps the events it got', () {
    final log = <int>[];
    final emitters = [Emitter<int>(), Emitter<int>()];
    final events = [emitters[0].event];
    final any = Event.any(events);
    events.add(emitters[1].event);
    any.listen(log.add);
    emitters[0].fire(0);
    emitters[1].fire(1);
    expect(log, [0]);
  });

  test('debounce waits 100 milliseconds unless told otherwise', () {
    final delays = <int>[];
    runZoned(
      () {
        final emitter = Emitter<int>();
        emitter.event.debounce<int>((_, e) => e).listen((_) {});
        emitter.fire(1);
      },
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          delays.add(duration.inMilliseconds);
          return parent.createTimer(zone, Duration.zero, callback);
        },
      ),
    );
    expect(delays, [100]);
  });

  test('debounce fires no missing event', () async {
    final log = <int>[];
    final emitter = Emitter<int>();
    final event = emitter.event.debounce<int>(
      (last, e) => (last ?? 0) + e,
      delay: null,
      flushOnListenerRemove: true,
    );
    event.listen(log.add);
    final second = event.listen((_) {});
    emitter.fire(1);
    second.dispose();
    expect(log, [1]);
    // Upstream now calls the listener with undefined.
    await Future<void>.delayed(Duration.zero);
    expect(log, [1]);
  });

  group('leak warnings, more', () {
    test('an empty name counts as none', () {
      final errors = <Object>[];
      final emitter = Emitter<void>(
        leakWarningThreshold: 2,
        leakWarningName: '',
        onListenerError: (error, _) => errors.add(error),
      );
      _quiet(() {
        emitter.event.listen((_) {});
        emitter.event.listen((_) {});
      });
      expect(
        [for (final error in errors) (error as ListenerLeakError).message],
        ['potential listener LEAK detected, dominated'],
      );
    });

    test('of two places with as many listeners the first is reported', () {
      final traces = <String>[];
      final emitter = Emitter<void>(
        leakWarningThreshold: 2,
        onListenerError: (_, stackTrace) => traces.add('$stackTrace'),
      );
      _quiet(() {
        emitter.event.listen((_) {});
        emitter.event.listen((_) {});
        // Another place, so that the trace differs.
        emitter.event.listen((_) {});
      });
      expect(traces, hasLength(2));
      expect(traces[1], traces[0]);
    });

    test('a removed listener leaves the others of its place', () {
      final details = <String>[];
      final emitter = Emitter<void>(
        leakWarningThreshold: 2,
        onListenerError: (error, _) =>
            details.add((error as ListenerLeakError).details),
      );
      IDisposable add() => emitter.event.listen((_) {});
      _quiet(() {
        for (var i = 0; i < 4; i++) {
          final listener = add();
          if (i == 2) listener.dispose();
        }
      });
      expect(details.map((text) => text.split('listener ').last), [
        '(1):',
        '(2):',
        '(2):',
      ]);
    });

    test('a global threshold of 0 is none', () {
      final restore = setGlobalLeakWarningThreshold(0);
      addTearDown(restore.dispose);
      final emitter = Emitter<int>(
        onListenerError: (_, _) => fail('no warning'),
      );
      final log = <int>[];
      for (var i = 0; i < 3; i++) {
        emitter.event.listen(log.add);
      }
      emitter.fire(1);
      expect(log, [1, 1, 1]);
    });

    test('the global threshold can be restored more than once', () {
      throwIfDisposablesAreLeaked(() {
        final restore = setGlobalLeakWarningThreshold(3);
        restore.dispose();
        setGlobalLeakWarningThreshold(4);
        restore.dispose();
        final emitter = Emitter<void>();
        for (var i = 0; i < 4; i++) {
          markAsSingleton(emitter.event.listen((_) {}));
        }
        expect(emitter.hasLeakageMonitor, isFalse);
      });
    });
  });
}

class _Nine implements Exception {}
