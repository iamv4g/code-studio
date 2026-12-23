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
    final changed = a.copyWith(
      lineNumber: left?.lineNumber,
      column: right?.column,
    );
    return [
      changed.toJson(),
      identical(changed, a),
      a.delta(dl, dc).toJson(),
      a.delta(dl).toJson(),
      a.delta().toJson(),
      a == b,
      left == right,
      a.isBefore(b),
      b.isBefore(a),
      a.isBeforeOrEqual(b),
      b.isBeforeOrEqual(a),
      a.compareTo(b),
      a.toString(),
    ];
  }
}
