import 'package:donaco/donaco.dart';

import '../scenario.dart';

/// Covers every member of `Position`.
class PositionScenario extends Scenario {
  const PositionScenario();

  @override
  String get name => 'position';

  @override
  Object? generate(Rng rng) => [
    for (var i = 0; i < 4; i++) coordinate(rng),
    for (var i = 0; i < 2; i++) rng.below(9) - 4,
    // Which of the optional values are left out.
    rng.below(4),
  ];

  @override
  Object? run(Object? input) {
    final [al, ac, bl, bc, dl, dc, omit] = (input! as List<Object?>)
        .cast<int>();
    final a = Position(al, ac);
    final b = Position(bl, bc);
    final left = omit & 1 != 0 ? null : a;
    final right = omit & 2 != 0 ? null : b;
    final changed = a.copyWith(left?.lineNumber, right?.column);
    return [
      changed.toJson(),
      identical(changed, a),
      a.delta(dl, dc).toJson(),
      a.delta(dl).toJson(),
      a.delta().toJson(),
      a.equals(b),
      Position.equalsOf(left, right),
      a.isBefore(b),
      Position.isBeforeOf(b, a),
      a.isBeforeOrEqual(b),
      Position.isBeforeOrEqualOf(b, a),
      Position.compare(a, b),
      a.clone().toJson(),
      identical(a.clone(), a),
      a.toString(),
      Position.lift(a).toJson(),
      identical(Position.lift(a), a),
      Position.isIPosition(left),
      Position.isIPosition('text'),
    ];
  }
}
