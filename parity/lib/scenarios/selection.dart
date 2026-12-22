import 'package:donaco/donaco.dart';

import '../scenario.dart';

/// Covers every member of `Selection`.
class SelectionScenario extends Scenario {
  const SelectionScenario();

  @override
  String get name => 'selection';

  @override
  Object? generate(Rng rng) => [
    for (var i = 0; i < 10; i++) coordinate(rng),
    rng.below(2),
    rng.below(4),
  ];

  @override
  Object? run(Object? input) {
    final [a0, a1, a2, a3, b0, b1, b2, b3, line, column, direction, omit] =
        (input! as List<Object?>).cast<int>();
    final a = Selection(a0, a1, a2, a3);
    final b = Selection(b0, b1, b2, b3);
    final copy = Selection.liftSelection(a);
    final range = Range(b0, b1, b2, b3);
    final p = Position(line, column);
    final d = SelectionDirection.values[direction];
    final left = omit & 1 != 0 ? null : [a, b];
    final right = omit & 2 != 0 ? null : [copy, b];
    // The members it inherits must see the overridden ones.
    final Range asRange = a;
    return [
      a.toJson(),
      a.toString(),
      a.equalsSelection(b),
      a.equalsSelection(copy),
      Selection.selectionsEqual(a, b),
      a.getDirection().index,
      asRange.setEndPosition(line, column).toJson(),
      asRange.setStartPosition(line, column).toJson(),
      a.getPosition().toJson(),
      a.getSelectionStart().toJson(),
      Selection.fromPositions(p).toJson(),
      Selection.fromPositions(p, a.getStartPosition()).toJson(),
      Selection.fromRange(range, d).toJson(),
      copy.toJson(),
      identical(copy, a),
      Selection.selectionsArrEqual(left, right),
      Selection.selectionsArrEqual([a], [a, b]),
      Selection.selectionsArrEqual([a, a], [a, b]),
      Selection.selectionsArrEqual([], []),
      Selection.isISelection(a),
      Selection.isISelection(range),
      Selection.isISelection(null),
      Range.isIRange(a),
      Selection.createWithDirection(b0, b1, b2, b3, d).toJson(),
      a.equalsRange(b),
      a.plusRange(b).toJson(),
      a.collapseToStart().toJson(),
      a.collapseToEnd().toJson(),
      a.delta(1).toJson(),
    ];
  }
}
