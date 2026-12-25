import 'package:donaco/src/editor/common/languages.dart';

import '../scenario.dart';

/// Covers the label, the icon and the names of `CompletionItemKind` in
/// `languages.ts`. The number of a kind is the same on both sides.
class CompletionItemKindsScenario extends Scenario {
  const CompletionItemKindsScenario();

  @override
  String get name => 'completionItemKinds';

  static const _names = [
    'method',
    'function',
    'constructor',
    'field',
    'variable',
    'class',
    'struct',
    'interface',
    'module',
    'property',
    'event',
    'operator',
    'unit',
    'value',
    'constant',
    'enum',
    'enum-member',
    'enumMember',
    'keyword',
    'text',
    'color',
    'file',
    'reference',
    'customcolor',
    'customColor',
    'folder',
    'type-parameter',
    'typeParameter',
    'account',
    'user',
    'issue',
    'tool',
    'snippet',
    'Method',
    'classType',
    'toString',
    '',
  ];

  @override
  Object? generate(Rng rng) => {
    'kind': rng.below(CompletionItemKind.values.length),
    'name': _names[rng.below(_names.length)],
  };

  @override
  Object? run(Object? input) {
    final {'kind': index as int, 'name': name as String} =
        input! as Map<String, Object?>;
    final kind = CompletionItemKind.values[index];
    return [
      kind.label,
      kind.icon.id,
      CompletionItemKind.fromName(name).index,
      CompletionItemKind.values.length,
    ];
  }
}
