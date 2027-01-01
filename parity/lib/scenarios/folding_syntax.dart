import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_ranges.dart';
import 'package:donaco/src/editor/contrib/folding/browser/indent_range_provider.dart';
import 'package:donaco/src/editor/contrib/folding/browser/region_provider.dart';
import 'package:donaco/src/editor/contrib/folding/browser/syntax_range_provider.dart';

import '../cursor_setup.dart' show createModel;
import '../scenario.dart';
import 'indentation.dart' show TwoLanguages;

/// Covers the regions that the providers of a language find: ranges of several providers in
/// any order, such as cover each other in part or are not in the text, and the limit.
class FoldingSyntaxScenario extends Scenario {
  const FoldingSyntaxScenario();

  @override
  String get name => 'foldingSyntax';

  static const _kinds = ['comment', 'imports', 'region', 'other', null, null];

  @override
  Object? generate(Rng rng) {
    final lineCount = 1 + rng.below(24);
    List<Object?> range() {
      final start = rng.below(lineCount + 1);
      return [start, start + rng.below(10), _kinds[rng.below(_kinds.length)]];
    }

    return {
      'lines': [for (var i = 0; i < lineCount; i++) '${'  ' * rng.below(3)}a'],
      'limit': rng.below(3) == 0 ? rng.below(8) : 5000,
      'providers': [
        for (var i = rng.below(3); i >= 0; i--)
          rng.below(4) == 0
              ? null
              : [for (var k = rng.below(12); k > 0; k--) range()],
      ],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final service = TwoLanguages(const [.new(), .new()]);
    final text = createModel(
      (input['lines']! as List).join('\n'),
      service,
      languages: TwoLanguages.names,
    );
    final limit = FoldingLimit(() => input['limit']! as int);
    final provider = SyntaxRangeProvider(
      text,
      [
        for (final ranges in input['providers']! as List<Object?>)
          _Provider([
            for (final range in ranges as List<Object?>? ?? const [])
              if (range case [
                final int start,
                final int end,
                final String? kind,
              ])
                FoldingRange(
                  start,
                  end,
                  kind: kind == null ? null : FoldingRangeKind(kind),
                ),
          ], hasAnswer: ranges != null),
      ],
      limit,
      fallback: IndentRangeProvider(text, service, limit),
      onDidChange: () {},
    );
    final regions = provider.compute(CancellationToken.none)! as FoldingRegions;
    final result = [
      '$regions',
      [for (var i = 0; i < regions.length; i++) regions.getKind(i)?.value],
      [limit.computed, limit.limited ?? false],
    ];
    provider.dispose();
    text.dispose();
    return result;
  }
}

class _Provider(
  final List<FoldingRange> _ranges, {
  required final bool hasAnswer,
}) with FoldingRangeProviderDefaults {
  @override
  List<FoldingRange>? provideFoldingRanges(
    ITextModel model,
    CancellationToken token,
  ) => hasAnswer ? _ranges : null;
}
