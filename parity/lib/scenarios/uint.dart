import 'package:donaco/src/base/common/uint.dart';

import '../scenario.dart';

/// Covers `uint.ts`.
class UintScenario extends Scenario {
  const UintScenario();

  @override
  String get name => 'uint';

  @override
  Object? generate(Rng rng) => [
    // Quarters around the limits of a byte.
    (rng.below(1048) - 12) / 4,
    // Integers around the limits.
    const [0, 0x7fffffff, 0xffffffff][rng.below(3)] + rng.below(5) - 2,
    rng.below(0x7fffffff) * 3,
  ];

  @override
  Object? run(Object? input) {
    final [byte, edge, large] = (input! as List<Object?>).cast<num>();
    return [
      toUint8(byte),
      toUint32(edge.toInt()),
      toUint32(large.toInt()),
      Constants.maxSafeSmallInteger,
      Constants.minSafeSmallInteger,
      Constants.maxUint8,
      Constants.maxUint16,
      Constants.maxUint32,
      Constants.unicodeSupplementaryPlaneBegin,
    ];
  }
}
