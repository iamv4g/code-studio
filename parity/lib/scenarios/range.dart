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
      a.isEmpty(),
      Range.isEmptyOf(b),
      a.containsPosition(p),
      Range.containsPositionOf(b, p),
      Range.strictContainsPosition(a, p),
      a.containsRange(b),
      Range.containsRangeOf(b, a),
      a.strictContainsRange(b),
      Range.strictContainsRangeOf(b, a),
      a.plusRange(b).toJson(),
      Range.plusRangeOf(b, a).toJson(),
      a.intersectRanges(b)?.toJson(),
      Range.intersectRangesOf(b, a)?.toJson(),
      a.equalsRange(right),
      Range.equalsRangeOf(left, right),
      a.getEndPosition().toJson(),
      Range.getEndPositionOf(b).toJson(),
      a.getStartPosition().toJson(),
      Range.getStartPositionOf(b).toJson(),
      a.setEndPosition(line, column).toJson(),
      a.setStartPosition(line, column).toJson(),
      a.collapseToStart().toJson(),
      Range.collapseToStartOf(b).toJson(),
      a.collapseToEnd().toJson(),
      Range.collapseToEndOf(b).toJson(),
      a.delta(delta).toJson(),
      a.isSingleLine(),
      Range.fromPositions(p).toJson(),
      Range.fromPositions(p, a.getStartPosition()).toJson(),
      Range.lift(left)?.toJson(),
      identical(Range.lift(a), a),
      Range.isIRange(left),
      Range.isIRange(p),
      Range.areIntersectingOrTouching(a, b),
      Range.areIntersecting(a, b),
      Range.areOnlyIntersecting(a, b),
      Range.compareRangesUsingStarts(a, b),
      Range.compareRangesUsingStarts(left, right),
      Range.compareRangesUsingEnds(a, b),
      Range.spansMultipleLines(a),
    ];
  }
}
