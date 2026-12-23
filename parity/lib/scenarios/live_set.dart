import 'package:donaco/src/base/common/live_map.dart';

import '../scenario.dart';

/// Compares `LiveSet`, which is ours, with a `Set` of JavaScript.
///
/// The operations take place while two iterations are under way. Runs of
/// neighboring elements are frequent, as the observables make them, and the set
/// becomes large enough to take its gaps out and to need an index.
class LiveSetScenario extends Scenario {
  const LiveSetScenario();

  @override
  String get name => 'liveSet';

  @override
  Object? generate(Rng rng) => {
    'size': rng.below(40),
    'operations': [
      for (var i = rng.below(25); i > 0; i--)
        [rng.below(16), rng.below(45), rng.below(12)],
    ],
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final log = <Object?>[];
    final set = LiveSet<int>();
    for (var i = 0; i < (input['size']! as int); i++) {
      set.add(i);
    }
    final iterators = [set.iterator, set.iterator];
    for (final operation in input['operations']! as List<Object?>) {
      final [action, start, count] = (operation! as List<Object?>).cast<int>();
      final elements = [for (var i = 0; i < count; i++) start + i];
      switch (action) {
        case 0 || 1 || 2 || 3 || 4:
          log.add(elements.map(set.remove).toList());
        case 5 || 6 || 7:
          log.add([for (final element in elements) set.contains(element)]);
        case 8 || 9 || 10:
          elements.forEach(set.add);
        case 11 || 12 || 13 || 14:
          final iterator = iterators[start % 2];
          for (final _ in elements) {
            if (!iterator.moveNext()) {
              // An iterator of JavaScript stays at its end.
              iterators[start % 2] = set.iterator;
              break;
            }
            log.add(iterator.current);
          }
        case _:
          if (start < 9) {
            set.clear();
          }
      }
      log.add([set.length, ...set]);
    }
    return log;
  }
}
