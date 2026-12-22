import 'package:donaco/src/editor/common/core/character_classifier.dart';

import '../scenario.dart';

const _codes = [-1, 0, 97, 254, 255, 256, 257, 0x3000];

/// Runs sequences of operations on `CharacterClassifier` and `CharacterSet`.
class CharacterClassifierScenario extends Scenario {
  const CharacterClassifierScenario();

  @override
  String get name => 'characterClassifier';

  @override
  Object? generate(Rng rng) => [
    const [-1, 0, 1, 255, 256][rng.below(5)],
    [
      for (var i = rng.below(8); i > 0; i--)
        // A code of -2 stands for `clear`.
        rng.below(8) == 0
            ? [-2, 0]
            : [
                _codes[rng.below(_codes.length)],
                const [-1, 0, 1, 2, 255, 256][rng.below(6)],
              ],
    ],
  ];

  @override
  Object? run(Object? input) {
    final [defaultValue as int, operations as List<Object?>] =
        input! as List<Object?>;
    final classifier = CharacterClassifier(defaultValue);
    final set = CharacterSet();
    List<Object?> state() => [
      for (final code in _codes) ...[classifier.get(code), set.has(code)],
    ];
    return [
      state(),
      for (final operation in operations)
        () {
          final [code, value] = (operation! as List<Object?>).cast<int>();
          if (code == -2) {
            classifier.clear();
            set.clear();
          } else {
            classifier.set(code, value);
            set.add(code);
          }
          return state();
        }(),
    ];
  }
}
