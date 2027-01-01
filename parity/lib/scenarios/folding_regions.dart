import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_ranges.dart';
import 'package:donaco/src/editor/contrib/folding/browser/indent_range_provider.dart';
import 'package:donaco/src/editor/contrib/folding/browser/region_provider.dart';

import '../cursor_setup.dart' show createModel;
import '../scenario.dart';
import 'indentation.dart' show TwoLanguages;

/// Covers the regions by indentation and markers, which the port works out from what it
/// knows of the lines before an edit and upstream from the whole text, and how the regions
/// that were found are joined with those that were folded.
class FoldingRegionsScenario extends Scenario {
  const FoldingRegionsScenario();

  @override
  String get name => 'foldingRegions';

  static const _lines = [
    ...['a', 'b {', '}', '  c', '  d', '    e', '      f', '\tg', ' \th'],
    ...['', '', '  ', '      ', '#region', '#endregion', '  #region'],
    ...['    #endregion', '#REGION', '#ENDREGION', '      i', '    j'],
  ];

  static List<Object?> _region(Rng rng) => switch (1 + rng.below(20)) {
    final start => [
      start,
      start + rng.below(4) * rng.below(5),
      rng.below(4) == 0 ? 'region' : null,
      rng.below(2) == 0,
      rng.below(3),
    ],
  };

  static List<Object?> _regions(Rng rng) {
    final regions = [for (var i = rng.below(9); i > 0; i--) _region(rng)];
    // The order that upstream asks for, but not always.
    if (rng.below(8) != 0) {
      regions.sort((a, b) => (a[0]! as int).compareTo(b[0]! as int));
    }
    return regions;
  }

  @override
  Object? generate(Rng rng) {
    List<String> lines(int count) => [
      for (var i = count; i > 0; i--) _lines[rng.below(_lines.length)],
    ];
    final text = lines(1 + rng.below(24));
    return {
      'lines': text,
      'tabSize': 1 + rng.below(4),
      'offSide': rng.below(2) == 0,
      'markers': rng.below(4),
      'limit': rng.below(3) == 0 ? rng.below(6) : 5000,
      'edits': [
        for (var i = rng.below(6); i > 0; i--)
          () {
            final edits = <Object?>[];
            var line = 1 + rng.below(8);
            for (var k = rng.below(4); k >= 0; k--) {
              final end = line + rng.below(3);
              edits.add([
                [line, 1 + rng.below(3), end, 1 + rng.below(4)],
                lines(rng.below(4)).join('\n'),
              ]);
              line = end + 1 + rng.below(6);
            }
            return edits;
          }(),
      ],
      'found': _regions(rng),
      'kept': _regions(rng),
      'lineCount': 15 + rng.below(20),
      'cursors': [for (var i = rng.below(3); i > 0; i--) 1 + rng.below(24)],
    };
  }

  static FoldingMarkers? _markers(int kind) {
    RegExp marker(String name, {required bool caseSensitive}) =>
        RegExp('^\\s*#$name', caseSensitive: caseSensitive);
    return switch (kind) {
      0 => null,
      _ => FoldingMarkers(
        start: marker('region', caseSensitive: kind == 1),
        end: marker('endregion', caseSensitive: kind != 2),
      ),
    };
  }

  static FoldingRegions _toRegions(Object? regions) => .fromRanges([
    for (final region in regions! as List<Object?>)
      if (region case [
        final int start,
        final int end,
        final String? kind,
        final bool isCollapsed,
        final int source,
      ])
        FoldRange(
          start,
          end,
          kind: kind == null ? null : FoldingRangeKind(kind),
          isCollapsed: isCollapsed,
          source: FoldSource.values[source],
        ),
  ]);

  static Object? _describe(FoldingRegions regions, int lineCount) => [
    '$regions',
    [
      for (var i = 0; i < regions.length; i++)
        [regions.getParentIndex(i), regions.getKind(i)?.value],
    ],
    [for (var line = 0; line <= lineCount + 1; line++) regions.findRange(line)],
  ];

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final configuration = LanguageConfiguration(
      folding: FoldingRules(
        offSide: input['offSide']! as bool,
        markers: _markers(input['markers']! as int),
      ),
    );
    final service = TwoLanguages([configuration, configuration]);
    final model = createModel(
      (input['lines']! as List).join('\n'),
      service,
      tabSize: input['tabSize']! as int,
      languages: TwoLanguages.names,
    );
    final limit = FoldingLimit(() => input['limit']! as int);
    final provider = IndentRangeProvider(model, service, limit);
    Object? compute() {
      final regions =
          provider.compute(CancellationToken.none)! as FoldingRegions;
      return [
        _describe(regions, model.lineCount),
        [limit.computed, limit.limited],
      ];
    }

    final results = [compute()];
    for (final edits in input['edits']! as List<Object?>) {
      model.pushEditOperations(null, [
        for (final edit in edits! as List<Object?>)
          if (edit
              case [
                [
                  final int line,
                  final int column,
                  final int endLine,
                  final int endColumn,
                ],
                final String text,
              ]
              when endLine <= model.lineCount)
            SingleEditOperation(
              range: Range(line, column, endLine, endColumn),
              text: text,
            ),
      ], null);
      results.add(compute());
    }
    provider.dispose();
    limit.dispose();
    model.dispose();

    final cursors = (input['cursors']! as List<Object?>).cast<int>();
    final lineCount = input['lineCount']! as int;
    final merged = _toRegions(input['found']).mergeWith(
      _toRegions(input['kept']),
      lineCount: lineCount,
      hasCursor: (start, end) =>
          cursors.any((line) => start <= line && line <= end),
    );
    return [results, _describe(merged, lineCount)];
  }
}
