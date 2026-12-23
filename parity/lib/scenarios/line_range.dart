import 'package:donaco/donaco.dart';

import '../scenario.dart';

/// Covers every member of `LineRange` and `LineRangeSet`.
class LineRangeScenario extends Scenario {
  const LineRangeScenario();

  @override
  String get name => 'lineRange';

  @override
  Object? generate(Rng rng) => {
    'a': _range(rng),
    'b': _range(rng),
    // In any order.
    'ends': [coordinate(rng), coordinate(rng)],
    'value': coordinate(rng) - 2 + rng.below(6),
    'margins': [rng.below(6) - 2, rng.below(6) - 2],
    'range': [for (var i = 0; i < 4; i++) coordinate(rng)],
    'ranges': _ranges(rng),
    'others': _ranges(rng),
    // Sorted lists, as joinMany wants them.
    'lists': [
      for (var i = rng.below(4); i > 0; i--)
        [
          for (var i = rng.below(3), start = 1; i > 0; i--)
            switch (start += 1 + rng.below(4)) {
              final from => [from, start += rng.below(3)],
            },
        ],
    ],
    'window': switch (1 + rng.below(20)) {
      final start => [start, start + rng.below(12)],
    },
  };

  static List<List<int>> _ranges(Rng rng) => [
    for (var i = rng.below(7); i > 0; i--)
      switch (1 + rng.below(24)) {
        final start => [start, start + rng.below(5)],
      },
  ];

  /// A range that is often empty, and seldom very long.
  static List<int> _range(Rng rng) {
    final start = coordinate(rng);
    return [
      start,
      rng.below(20) == 0 && start < 5
          ? coordinate(rng) + 4
          : start + rng.below(6),
    ];
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    List<int> numbers(String key) => (input[key]! as List<Object?>).cast();
    List<LineRange> lineRanges(Object? list) => [
      for (final ends in list! as List<Object?>)
        LineRange.deserialize(ends! as List<Object?>),
    ];
    final [a0, a1] = numbers('a');
    final [b0, b1] = numbers('b');
    final [e0, e1] = numbers('ends');
    final [m0, m1] = numbers('margins');
    final [r0, r1, r2, r3] = numbers('range');
    final value = input['value']! as int;
    final a = LineRange(a0, a1);
    final b = LineRange(b0, b1);
    final range = Range(r0, r1, r2, r3);
    final ranges = lineRanges(input['ranges']);
    return [
      a.startLineNumber,
      a.endLineNumberExclusive,
      a.toString(),
      a.serialize(),
      a.isEmpty,
      a.length,
      a == b,
      a == LineRange(a0, a1),
      attempt(() => LineRange(e0, e1).toString()),
      attempt(() => LineRange.ofLength(value, m0).toString()),
      LineRange.fromRange(range).toString(),
      LineRange.fromRangeInclusive(range).toString(),
      LineRange.compareByStart(a, b),
      _strings(a.subtract(b)),
      _strings(b.subtract(a)),
      identical(a.subtract(null).single, a),
      attempt(() => LineRange.joinAll(ranges).toString()),
      _strings(
        LineRange.joinMany([
          for (final list in input['lists']! as List<Object?>) lineRanges(list),
        ]),
      ),
      a.contains(value),
      a.containsRange(b),
      a.delta(m0).toString(),
      attempt(() => a.deltaLength(m0).toString()),
      a.join(b).toString(),
      a.intersect(b)?.toString(),
      a.intersectsStrict(b),
      a.intersectsOrTouches(b),
      a.toInclusiveRange()?.toString(),
      a.toExclusiveRange().toString(),
      if (a.length < 100) ...[
        a.mapToLineArray((lineNumber) => lineNumber * 2),
        () {
          final seen = <int>[];
          a.forEach(seen.add);
          return seen;
        }(),
      ],
      a.toOffsetRange().toString(),
      a.distanceToRange(b),
      a.distanceToLine(value),
      attempt(() => a.addMargin(m0, m1).toString()),
      _runSet(
        ranges,
        lineRanges(input['others']),
        numbers('window'),
        value,
        m0,
      ),
    ];
  }

  static Object _runSet(
    List<LineRange> ranges,
    List<LineRange> others,
    List<int> window,
    int value,
    int delta,
  ) {
    final set = LineRangeSet();
    final steps = <Object?>[];
    for (final range in ranges) {
      set.addRange(range);
      steps.add([
        _strings(set.ranges),
        // Whether the set has the object that was added.
        [for (final other in set.ranges) identical(other, range)],
      ]);
    }
    final other = LineRangeSet();
    others.forEach(other.addRange);
    final range = LineRange(window[0], window[1]);
    final union = set.getUnion(other);
    return [
      steps,
      set.toString(),
      identical(set.ranges, set.ranges),
      [for (var line = 0; line < 30; line++) set.contains(line)],
      set.contains(value),
      set.intersects(range),
      union.toString(),
      identical(union, set),
      identical(union, other),
      set.subtractFrom(range).toString(),
      set.getIntersection(other).toString(),
      other.getIntersection(set).toString(),
      set.getWithDelta(delta).toString(),
    ];
  }

  static List<String> _strings(List<LineRange> ranges) => [
    for (final range in ranges) range.toString(),
  ];
}
