import 'package:donaco/donaco.dart';

import '../scenario.dart';

/// Covers `rangeMapping.ts` and `linesDiffComputer.ts` of `common/diff`: what a
/// diff is made of.
class LineRangeMappingScenario extends Scenario {
  const LineRangeMappingScenario();

  @override
  String get name => 'lineRangeMapping';

  @override
  Object? generate(Rng rng) {
    final original = [
      for (var i = 1 + rng.below(6); i > 0; i--)
        ['', 'a', 'bc', 'def'][rng.below(4)],
    ];
    final text = ArrayText(original);
    final edit = _generateEdit(rng, original);
    final modified = edit.apply(text).split('\n');
    final newRanges = edit.newRanges;
    return {
      'original': original,
      'modified': modified,
      'changes': [
        for (final (i, replacement) in edit.replacements.indexed)
          [_ends(replacement.range), _ends(newRanges[i])],
      ],
      // Not in order, so that it is no diff.
      'shuffled': rng.below(8) == 0,
      'mappings': [
        for (var i = 1 + rng.below(3); i > 0; i--)
          [..._lines(rng, original.length), ..._lines(rng, modified.length)],
      ],
      'clip': [..._lines(rng, 8), ..._lines(rng, 8)],
    };
  }

  /// Replacements in their order, some of them next to each other.
  static TextEdit _generateEdit(Rng rng, List<String> lines) {
    final positions = [
      for (final (i, line) in lines.indexed)
        for (var column = 1; column <= line.length + 1; column++)
          Position(i + 1, column),
    ];
    final replacements = <TextReplacement>[];
    var index = rng.below(3);
    while (index < positions.length) {
      final end = (index + rng.below(rng.below(3) == 0 ? 7 : 2)).clamp(
        index,
        positions.length - 1,
      );
      replacements.add(
        TextReplacement(
          Range.fromPositions(positions[index], positions[end]),
          ['', '', 'x', '\n', 'x\n', '\ny', 'x\ny\nz'][rng.below(7)],
        ),
      );
      index = end + (rng.below(5) == 0 ? 0 : 1 + rng.below(6));
      if (replacements.length == 4) break;
    }
    return TextEdit(replacements);
  }

  static List<int> _lines(Rng rng, int lineCount) {
    final start = 1 + rng.below(lineCount + 1);
    return [start, start + rng.below(lineCount + 2 - start)];
  }

  static List<int> _ends(Range range) => [
    range.startLineNumber,
    range.startColumn,
    range.endLineNumber,
    range.endColumn,
  ];

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    List<String> lines(String key) => (input[key]! as List<Object?>).cast();
    List<List<int>> numbers(String key) => [
      for (final row in input[key]! as List<Object?>)
        (row! as List<Object?>).cast(),
    ];
    final original = lines('original');
    final modified = lines('modified');
    final originalText = ArrayText(original);
    final modifiedText = ArrayText(modified);

    final changes = [
      for (final change in input['changes']! as List<Object?>)
        if ([
              for (final range in change! as List<Object?>)
                (range! as List<Object?>).cast<int>(),
            ]
            case [final from, final to])
          RangeMapping(
            Range(from[0], from[1], from[2], from[3]),
            Range(to[0], to[1], to[2], to[3]),
          ),
    ];
    if (input['shuffled']! as bool) {
      changes.setAll(0, changes.reversed.toList());
    }

    final mappings = [
      for (final [a, b, c, d] in numbers('mappings'))
        LineRangeMapping(LineRange(a, b), LineRange(c, d)),
    ];
    final [a, b, c, d] = (input['clip']! as List<Object?>).cast<int>();

    final errors = <String?>[];
    final previousHandler = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (error, _) =>
        errors.add((error as BugIndicatingError).message);
    try {
      return [
        [
          for (final change in changes)
            [
              '$change',
              '${change.flip()}',
              _detailed(change.toLineRangeMapping(originalText, modifiedText)),
              change.toTextEdit(modifiedText).toString(),
            ],
        ],
        attempt(() {
          RangeMapping.assertSorted(changes);
          return null;
        }),
        attempt(
          () => _detailed(DetailedLineRangeMapping.fromRangeMappings(changes)),
        ),
        for (final dontAssertStartLine in [false, true]) ...[
          attempt(() {
            final result = dontAssertStartLine
                ? lineRangeMappingsFromRangeMappings(
                    changes,
                    originalText,
                    modifiedText,
                    dontAssertStartLine: true,
                  )
                : lineRangeMappingsFromRangeMappings(
                    changes,
                    originalText,
                    modifiedText,
                  );
            final move = MovedText(
              LineRangeMapping(LineRange(a, b), LineRange(c, d)),
              result,
            );
            return [
              [for (final mapping in result) _detailed(mapping)],
              [for (final mapping in result) _detailed(mapping.flip())],
              '${move.flip().lineRangeMapping}',
              [for (final mapping in move.flip().changes) _detailed(mapping)],
              [
                for (final replacement in DetailedLineRangeMapping.toTextEdit([
                  ...result,
                  DetailedLineRangeMapping(
                    LineRange(a, b),
                    LineRange(c, d),
                    null,
                  ),
                ], modifiedText).replacements)
                  '$replacement',
              ],
            ];
          }),
          errors.length,
        ],
        errors,
        for (final mapping in mappings)
          [
            '$mapping',
            '${mapping.flip()}',
            '${mapping.join(mappings.first)}',
            attempt(() => '${mapping.toRangeMapping()}'),
            attempt(() => '${mapping.toValidRangeMapping(original, modified)}'),
            attempt(
              () => _detailed(
                DetailedLineRangeMapping(
                  mapping.original,
                  mapping.modified,
                  null,
                ).withInnerChangesFromLineRanges(),
              ),
            ),
            _change(mapping.toChange()),
            '${LineRangeMapping.fromChange(mapping.toChange())}',
          ],
        attempt(
          () => LineRangeMapping.inverse(
            mappings,
            originalLineCount: original.length,
            modifiedLineCount: modified.length,
          ).join(' '),
        ),
        LineRangeMapping.clip(
          mappings,
          LineRange(a, b),
          LineRange(c, d),
        ).join(' '),
      ];
    } finally {
      errorHandler.unexpectedErrorHandler = previousHandler;
    }
  }

  static Object _detailed(DetailedLineRangeMapping mapping) => [
    '$mapping',
    mapping.innerChanges?.join(' '),
  ];

  static Object _change(ChangedLines change) => [
    change.originalStartLineNumber,
    change.originalEndLineNumber,
    change.modifiedStartLineNumber,
    change.modifiedEndLineNumber,
  ];
}
