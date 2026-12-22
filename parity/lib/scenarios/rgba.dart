import 'package:donaco/donaco.dart';

import '../scenario.dart';

/// Covers every member of `RGBA8`.
class RgbaScenario extends Scenario {
  const RgbaScenario();

  @override
  String get name => 'rgba';

  @override
  Object? generate(Rng rng) => [
    for (var i = 0; i < 4; i++) rng.below(262) - 3,
    // Which component differs in the second color; 4 is none.
    rng.below(5),
  ];

  @override
  Object? run(Object? input) {
    final [...components, changed] = (input! as List<Object?>).cast<int>();
    List<int> fields(RGBA8 color) => [color.r, color.g, color.b, color.a];
    RGBA8 create(List<int> c) => RGBA8(c[0], c[1], c[2], c[3]);
    final a = create(components);
    final b = create([
      for (var i = 0; i < 4; i++) components[i] + (i == changed ? 1 : 0),
    ]);
    return [
      fields(a),
      fields(b),
      a.equals(b),
      fields(RGBA8.empty),
      RGBA8.clamp(components[0]),
    ];
  }
}
