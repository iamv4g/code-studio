import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:donaco/src/base/common/observable.dart';

import 'measure.dart';

/// The same graphs as in `observables.ts`, with 1000 nodes each.
void main() {
  const count = 1000;
  var sum = 0;

  {
    final source = ObservableValue(0);
    final deriveds = [
      for (var i = 0; i < count; i++)
        derived((reader) => source.read(reader) + i),
    ];
    final run = autorun((reader) {
      for (final derived in deriveds) {
        sum += derived.read(reader);
      }
    });
    measure('deriveds of one source', count, (i) => source.set(i + 1, null));
    run.dispose();
  }
  {
    final source = ObservableValue(0);
    IObservable<int> last = source;
    for (var i = 0; i < count; i++) {
      final previous = last;
      last = derived((reader) => previous.read(reader) + 1);
    }
    final end = last;
    final run = autorun((reader) => sum += end.read(reader));
    measure('chain of deriveds', count, (i) => source.set(i + 1, null));
    run.dispose();
  }
  {
    final sources = [for (var i = 0; i < count; i++) ObservableValue(0)];
    final run = autorun((reader) {
      for (final source in sources) {
        sum += source.read(reader);
      }
    });
    measure('sources in a transaction', count, (i) {
      transaction((tx) {
        for (final source in sources) {
          source.set(i + 1, tx);
        }
      });
    });
    run.dispose();
  }
  {
    final source = ObservableValue(0);
    final runs = DisposableStore();
    for (var i = 0; i < count; i++) {
      runs.add(autorun((reader) => sum += source.read(reader)));
    }
    measure('autoruns of one source', count, (i) => source.set(i + 1, null));
    runs.dispose();
  }
  {
    final source = ObservableValue(0);
    final deriveds = [
      for (var i = 0; i < count; i++)
        derived((reader) => source.read(reader) + i),
    ];
    measure('deriveds observed and left', count, (_) {
      autorun((reader) {
        for (final derived in deriveds) {
          sum += derived.read(reader);
        }
      }).dispose();
    });
  }
  {
    final source = ObservableValue(1);
    final value = derived((reader) => source.read(reader));
    final observer = keepObserved(value);
    measure('reads of a known value', count, (_) {
      for (var i = 0; i < count; i++) {
        sum += value.get();
      }
    });
    observer.dispose();
  }
  // So that no compiler leaves the work out.
  if (sum == 42) {
    print(sum);
  }
}
