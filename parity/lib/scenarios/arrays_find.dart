import 'package:donaco/src/base/common/arrays_find.dart';

import '../scenario.dart';

/// Covers the ported functions of `arraysFind.ts` and `MonotonousArray`.
class ArraysFindScenario extends Scenario {
  const ArraysFindScenario();

  @override
  String get name => 'arraysFind';

  @override
  Object? generate(Rng rng) {
    final items = [for (var i = rng.below(9); i > 0; i--) rng.below(8)];
    final start = rng.below(items.length + 1);
    return {
      'items': items,
      'limit': rng.below(10) - 1,
      'window': [start, start + rng.below(items.length - start + 1)],
      // Not in order, so that some break the rule of MonotonousArray.
      'limits': [for (var i = rng.below(5); i > 0; i--) rng.below(10) - 1],
      'checked': rng.below(2) == 0,
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    List<int> numbers(String key) => (input[key]! as List<Object?>).cast();
    final items = numbers('items');
    final sorted = [...items]..sort();
    final limit = input['limit']! as int;
    final [start, end] = numbers('window');
    // The index tells equal items apart.
    final pairs = [
      for (final (index, value) in items.indexed) [value, index],
    ];
    int compare(List<int> a, List<int> b) => a[0] - b[0];
    return [
      findLastMonotonous(sorted, (n) => n <= limit),
      findLastIdxMonotonous(sorted, (n) => n <= limit),
      findLastIdxMonotonous(
        sorted,
        (n) => n <= limit,
        startIdx: start,
        endIdxEx: end,
      ),
      findFirstMonotonous(sorted, (n) => n >= limit),
      findFirstIdxMonotonousOrArrLen(sorted, (n) => n >= limit),
      findFirstIdxMonotonousOrArrLen(
        sorted,
        (n) => n >= limit,
        startIdx: start,
        endIdxEx: end,
      ),
      findFirstMax(pairs, compare),
      findLastMax(pairs, compare),
      findFirstMin(pairs, compare),
      findMaxIdx(pairs, compare),
      _runMonotonous(
        sorted,
        numbers('limits'),
        checked: input['checked']! as bool,
      ),
    ];
  }

  static List<Object?> _runMonotonous(
    List<int> sorted,
    List<int> limits, {
    required bool checked,
  }) {
    final array = MonotonousArray(sorted);
    MonotonousArray.assertInvariants = checked;
    try {
      return [
        for (final limit in limits)
          () {
            try {
              return array.findLastMonotonous((n) => n <= limit);
            } on StateError catch (error) {
              return {'error': error.message};
            }
          }(),
      ];
    } finally {
      MonotonousArray.assertInvariants = false;
    }
  }
}
