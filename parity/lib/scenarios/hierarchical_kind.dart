import 'package:donaco/src/base/common/hierarchical_kind.dart';

import '../scenario.dart';

/// Covers `hierarchicalKind.ts`.
class HierarchicalKindScenario extends Scenario {
  const HierarchicalKindScenario();

  @override
  String get name => 'hierarchicalKind';

  static const _parts = ['a', 'b', 'ab', 'a', '', '.', '@@none@@'];

  static String _kind(Rng rng) =>
      [for (var i = rng.below(4); i > 0; i--) _parts[rng.below(_parts.length)]]
          .join('.');

  @override
  Object? generate(Rng rng) => {
    'a': _kind(rng),
    'b': _kind(rng),
    'part': _parts[rng.below(_parts.length)],
  };

  @override
  Object? run(Object? input) {
    final {'a': a as String, 'b': b as String, 'part': part as String} =
        input! as Map<String, Object?>;
    final kind = HierarchicalKind(a);
    final other = HierarchicalKind(b);
    return [
      kind == other,
      kind.contains(other),
      kind.intersects(other),
      kind.append(part).value,
      HierarchicalKind.none.intersects(kind),
      kind.contains(.empty),
    ];
  }
}
