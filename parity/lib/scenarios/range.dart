import 'package:donaco/donaco.dart';

import '../scenario.dart';

/// Covers every member of `Range`.
class RangeScenario extends Scenario {
  const RangeScenario();

  @override
  String get name => 'range';

  @override
  Object? generate(Rng rng) => [
    // Two ranges and one position, close together so that edges meet.
    for (var i = 0; i < 10; i++) coordinate(rng),
    rng.below(5) - 2,
    rng.below(4),
  ];

  @override
  Object? run(Object? input) {
    final [a0, a1, a2, a3, b0, b1, b2, b3, line, column, delta, omit] =
        (input! as List<Object?>).cast<int>();
    final a = Range(a0, a1, a2, a3);
    final b = Range(b0, b1, b2, b3);
    final p = Position(line, column);
    final left = omit & 1 != 0 ? null : a;
    final right = omit & 2 != 0 ? null : b;
    return [
      a.toJson(),
      a.toString(),
      a.isEmpty,
      b.isEmpty,
      a.containsPosition(p),
      b.containsPosition(p),
      a.strictContainsPosition(p),
      a.containsRange(b),
      b.containsRange(a),
      a.strictContainsRange(b),
      b.strictContainsRange(a),
      a.plusRange(b).toJson(),
      b.plusRange(a).toJson(),
      a.intersectRanges(b)?.toJson(),
      b.intersectRanges(a)?.toJson(),
      a.equalsRange(right),
      left == right,
      a.endPosition.toJson(),
      b.endPosition.toJson(),
      a.startPosition.toJson(),
      b.startPosition.toJson(),
      a.setEndPosition(line, column).toJson(),
      a.setStartPosition(line, column).toJson(),
      a.collapseToStart().toJson(),
      b.collapseToStart().toJson(),
      a.collapseToEnd().toJson(),
      b.collapseToEnd().toJson(),
      a.delta(delta).toJson(),
      a.isSingleLine,
      Range.fromPositions(p).toJson(),
      Range.fromPositions(p, a.startPosition).toJson(),
      Range.lift(b).toJson(),
      identical(Range.lift(a), a),
      a.isIntersectingOrTouching(b),
      a.isIntersecting(b),
      a.isOnlyIntersecting(b),
      Range.compareRangesUsingStarts(a, b),
      Range.compareRangesUsingStarts(left, right),
      Range.compareRangesUsingEnds(a, b),
      a.spansMultipleLines,
    ];
  }
}
