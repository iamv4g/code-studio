import 'package:donaco/donaco.dart';

import '../scenario.dart';

/// Covers every member of `OffsetRange` and `OffsetRangeSet`.
class OffsetRangeScenario extends Scenario {
  const OffsetRangeScenario();

  @override
  String get name => 'offsetRange';

  @override
  Object? generate(Rng rng) => {
    'a': _range(rng),
    'b': _range(rng),
    // In any order.
    'ends': [coordinate(rng), coordinate(rng)],
    'value': coordinate(rng) - 4 + rng.below(12),
    'margins': [rng.below(6) - 2, rng.below(6) - 2],
    'items': [for (var i = rng.below(7); i > 0; i--) rng.below(10)],
    // Further apart, so that some stay separate.
    'ranges': [
      for (var i = rng.below(7); i > 0; i--)
        switch (rng.below(24) - 4) {
          final start => [start, start + rng.below(5)],
        },
    ],
    'window': switch (rng.below(20) - 4) {
      final start => [start, start + rng.below(12)],
    },
  };

  /// A range around 0 that is often empty, and seldom very long.
  static List<int> _range(Rng rng) {
    final start = coordinate(rng) - 3;
    return [
      start,
      rng.below(20) == 0 && start < 5
          ? coordinate(rng) + 2
          : start + rng.below(6),
    ];
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    List<int> numbers(String key) => (input[key]! as List<Object?>).cast();
    final [a0, a1] = numbers('a');
    final [b0, b1] = numbers('b');
    final [e0, e1] = numbers('ends');
    final [m0, m1] = numbers('margins');
    final value = input['value']! as int;
    final items = numbers('items');
    final text = items.join();
    final a = OffsetRange(a0, a1);
    final b = OffsetRange(b0, b1);
    return [
      _json(a),
      a.toString(),
      a.isEmpty,
      a.length,
      a == b,
      a == OffsetRange(a0, a1),
      attempt(() => _json(OffsetRange(e0, e1))),
      _json(OffsetRange.tryCreate(e0, e1)),
      attempt(() => _json(OffsetRange.ofLength(value))),
      attempt(() => _json(OffsetRange.ofStartAndLength(value, m0))),
      _json(OffsetRange.emptyAt(value)),
      _json(a.delta(m0)),
      attempt(() => _json(a.deltaStart(m0))),
      attempt(() => _json(a.deltaEnd(m0))),
      a.containsRange(b),
      a.contains(value),
      _json(a.join(b)),
      _json(a.intersect(b)),
      a.intersectionLength(b),
      a.intersects(b),
      a.intersectsOrTouches(b),
      a.isBefore(b),
      a.isAfter(b),
      a.slice(items),
      identical(a.slice(items), items),
      a.substring(text),
      attempt(() => a.clip(value)),
      attempt(() => a.clipCyclic(value)),
      if (a.length < 100) ...[
        a.map((offset) => offset * 2),
        () {
          final seen = <int>[];
          a.forEach(seen.add);
          return seen;
        }(),
      ],
      attempt(() => _json(a.joinRightTouching(b))),
      attempt(() => _json(a.withMargin(m0))),
      attempt(() => _json(a.withMargin(m0, m1))),
      _runSet([
        for (final range in input['ranges']! as List<Object?>)
          (range! as List<Object?>).cast(),
      ], numbers('window')),
    ];
  }

  static Object _runSet(List<List<int>> ranges, List<int> window) {
    final set = OffsetRangeSet();
    final list = <OffsetRange>[];
    final steps = <Object?>[];
    for (final [start, end] in ranges) {
      final range = OffsetRange(start, end);
      set.addRange(range);
      range.addTo(list);
      steps.add([
        [for (final range in set.ranges) _json(range)],
        [for (final range in list) _json(range)],
        // Whether the list has the object that was added.
        [for (final other in list) identical(other, range)],
      ]);
    }
    final other = OffsetRange(window[0], window[1]);
    return [
      steps,
      set.toString(),
      set.length,
      set.intersectsStrict(other),
      set.intersectWithRange(other).toString(),
      set.intersectWithRangeLength(other),
      identical(set.ranges, set.ranges),
    ];
  }

  static Object? _json(OffsetRange? range) => range == null
      ? null
      : {'start': range.start, 'endExclusive': range.endExclusive};
}
