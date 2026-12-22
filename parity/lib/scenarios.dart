/// All scenarios. Add a new one here and in `parity/upstream/main.ts`.
library;

import 'scenario.dart';
import 'scenarios/edit_operation.dart';
import 'scenarios/position.dart';
import 'scenarios/range.dart';
import 'scenarios/rgba.dart';
import 'scenarios/selection.dart';

const scenarios = <Scenario>[
  EditOperationScenario(),
  PositionScenario(),
  RangeScenario(),
  RgbaScenario(),
  SelectionScenario(),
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
