import 'package:donaco/src/editor/common/languages.dart';

import '../scenario.dart';

/// Covers the label, the icon and the text for a screen reader of `SymbolKind`
/// in `languages.ts`. The number of a kind is the same on both sides.
class SymbolKindsScenario extends Scenario {
  const SymbolKindsScenario();

  @override
  String get name => 'symbolKinds';

  static const _names = ['', 'a', 'operator()', '{0}', '{1} b', r'$1', 'ß\n'];

  @override
  Object? generate(Rng rng) => {
    'kind': rng.below(SymbolKind.values.length),
    'name': _names[rng.below(_names.length)],
  };

  @override
  Object? run(Object? input) {
    final {'kind': index as int, 'name': name as String} =
        input! as Map<String, Object?>;
    final kind = SymbolKind.values[index];
    return [kind.label, kind.icon.id, kind.ariaLabel(name)];
  }
}
