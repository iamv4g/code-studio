import 'package:donaco/src/base/common/arrays.dart';

import '../scenario.dart';

/// Covers `binarySearch2` and `CallbackIterable` of `arrays.ts`.
class ArraysScenario extends Scenario {
  const ArraysScenario();

  @override
  String get name => 'arrays';

  @override
  Object? generate(Rng rng) => {
    'items': [for (var i = rng.below(12); i > 0; i--) rng.below(12)],
    'key': rng.below(14) - 1,
    'divisor': 1 + rng.below(4),
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final items = (input['items']! as List<Object?>).cast<int>();
    final sorted = [...items]..sort();
    final key = input['key']! as int;
    final divisor = input['divisor']! as int;

    // The index tells equal items apart, and the log shows who asked for what.
    final log = <Object?>[];
    final iterable = CallbackIterable<List<int>>((callback) {
      for (final (index, item) in items.indexed) {
        log.add(index);
        if (!callback([item, index])) {
          break;
        }
      }
    });
    final some = iterable.where((item) => item[0] % divisor == 0);
    final taken = <Object?>[];
    some.map((item) => item[0]).iterate((item) {
      taken.add(item);
      return item < key;
    });
    return [
      binarySearch2(sorted.length, (index) => sorted[index] - key),
      taken,
      iterable.map((item) => item[0] * 2).toList(),
      some.toList(),
      some.lastWhereOrNull((item) => item[0] < key),
      some.findLastMaxBy((a, b) => a[0] - b[0]),
      const CallbackIterable<int>.empty().toList(),
      log,
    ];
  }
}
