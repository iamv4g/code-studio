import 'package:donaco/donaco.dart';

import 'measure.dart';

class _Counter() implements IDisposable {
  static int calls = 0;

  @override
  void dispose() => calls = (calls + 1) % 1000003;
}

/// The same work as in `disposables.ts`.
void main() {
  for (final count in [2, 100, 10000]) {
    final disposables = [for (var i = 0; i < count; i++) _Counter()];
    // So that a round for few disposables is not only the loop around it
    final stores = 10000 ~/ count;
    measure('store with $count: add all and dispose', stores * count, (_) {
      for (var i = 0; i < stores; i++) {
        final store = DisposableStore();
        for (final disposable in disposables) {
          store.add(disposable);
        }
        store.dispose();
      }
    });
    final store = DisposableStore();
    for (final disposable in disposables) {
      store.add(disposable);
    }
    measure('store with $count: delete one and add it', 1000, (_) {
      for (var i = 0; i < 1000; i++) {
        final disposable = disposables[i * 7919 % count];
        store
          ..delete(disposable)
          ..add(disposable);
      }
    });
    store.dispose();
    final map = DisposableMap<int, IDisposable>();
    measure('map with $count: set all and clear', stores * count, (_) {
      for (var i = 0; i < stores; i++) {
        for (var key = 0; key < count; key++) {
          map.set(key, disposables[key]);
        }
        map.clearAndDisposeAll();
      }
    });
    map.dispose();
  }

  var sum = 0;
  for (final count in [1, 3, 1000]) {
    final emitters = 3000 ~/ count;
    measure('emitter with $count: listen and dispose', emitters * count, (_) {
      for (var i = 0; i < emitters; i++) {
        final emitter = Emitter<int>();
        final store = DisposableStore();
        for (var j = 0; j < count; j++) {
          store.add(emitter.event.listen((value) => sum += value));
        }
        store.dispose();
        emitter.dispose();
      }
    });
    final emitter = Emitter<int>();
    for (var j = 0; j < count; j++) {
      emitter.event.listen((value) => sum = (sum + value) % 1000003);
    }
    measure('emitter with $count: fire, for each listener', 3000, (_) {
      for (var i = 0; i < emitters; i++) {
        emitter.fire(i);
      }
    });
    emitter.dispose();
  }
  keep(sum + _Counter.calls);
}
