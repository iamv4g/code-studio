import 'package:donaco/donaco.dart';

import '../scenario.dart';

/// Covers every member of `EditOperation`.
class EditOperationScenario extends Scenario {
  const EditOperationScenario();

  @override
  String get name => 'editOperation';

  @override
  Object? generate(Rng rng) => [
    for (var i = 0; i < 4; i++) coordinate(rng),
    [null, '', 'text'][rng.below(3)],
  ];

  @override
  Object? run(Object? input) {
    final [a as int, b as int, c as int, d as int, text as String?] =
        input! as List<Object?>;
    final range = Range(a, b, c, d);
    return [
      for (final operation in [
        EditOperation.insert(Position(a, b), text ?? 'none'),
        EditOperation.delete(range),
        EditOperation.replace(range, text),
        EditOperation.replaceMove(range, text),
      ]) ...[
        operation.range,
        identical(operation.range, range),
        operation.text,
        operation.forceMoveMarkers,
      ],
    ];
  }
}
