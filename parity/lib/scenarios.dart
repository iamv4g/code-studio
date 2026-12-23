/// All scenarios. Add a new one here and in `parity/upstream/main.ts`.
library;

import 'scenario.dart';
import 'scenarios/char_code.dart';
import 'scenarios/character_classifier.dart';
import 'scenarios/column_range.dart';
import 'scenarios/edit_operation.dart';
import 'scenarios/eol_counter.dart';
import 'scenarios/errors.dart';
import 'scenarios/offset_range.dart';
import 'scenarios/position.dart';
import 'scenarios/range.dart';
import 'scenarios/rgba.dart';
import 'scenarios/selection.dart';
import 'scenarios/uint.dart';

const scenarios = <Scenario>[
  CharCodeScenario(),
  CharacterClassifierScenario(),
  ColumnRangeScenario(),
  EditOperationScenario(),
  EolCounterScenario(),
  ErrorsScenario(),
  OffsetRangeScenario(),
  PositionScenario(),
  RangeScenario(),
  RgbaScenario(),
  SelectionScenario(),
  UintScenario(),
];

/// Runs every input of [cases], which maps scenario names to input lists.
Map<String, Object?> runAll(Map<String, Object?> cases) => {
  for (final scenario in scenarios)
    if (cases[scenario.name] case final List<Object?> inputs)
      scenario.name: [for (final input in inputs) _run(scenario, input)],
};

Object? _run(Scenario scenario, Object? input) {
  try {
    return scenario.run(input);
  } on Object {
    // Error texts differ between the languages; that both fail is compared.
    return const {'threw': true};
  }
}
