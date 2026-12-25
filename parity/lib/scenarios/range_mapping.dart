import 'package:donaco/donaco.dart' hide RangeMapping;
import 'package:donaco/src/editor/common/core/ranges/range_mapping.dart';

import '../scenario.dart';

/// Covers every member of `core/ranges/rangeMapping.ts`.
class RangeMappingScenario extends Scenario {
  const RangeMappingScenario();

  @override
  String get name => 'rangeMapping';

  @override
  Object? generate(Rng rng) => {
    'mappings': _mappings(rng),
    'range': [for (var i = 0; i < 4; i++) coordinate(rng)],
  };

  /// Mappings whose ranges are sorted and do not overlap, on both sides.
  static List<Object?> _mappings(Rng rng) {
    List<int> next(int line, int column) {
      final to = line + rng.below(3) ~/ 2;
      return [
        line,
        column,
        to,
        to == line ? column + rng.below(3) : 1 + rng.below(3),
      ];
    }

    var original = [1, 1, 1, 1];
    var modified = [1, 1, 1, 1];
    List<int> after(List<int> range) {
      final skipped = rng.below(3) ~/ 2;
      return next(
        range[2] + skipped,
        skipped == 0 ? range[3] + rng.below(3) : 1 + rng.below(3),
      );
    }

    return [
      for (var i = rng.below(4); i > 0; i--)
        [original = after(original), modified = after(modified)],
    ];
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    Range range(Object? ends) {
      final [a, b, c, d] = (ends! as List<Object?>).cast<int>();
      return Range(a, b, c, d);
    }

    final mapping = RangeMapping([
      for (final pair
          in (input['mappings']! as List<Object?>).cast<List<Object?>>())
        SingleRangeMapping(range(pair[0]), range(pair[1])),
    ]);
    final reversed = mapping.reverse();
    final mapped = range(input['range']);
    return [
      for (final mapping in [mapping, reversed]) ...[
        [for (final single in mapping.mappings) single.toString()],
        for (var line = 1; line < 5; line++)
          for (var column = 1; column < 6; column++)
            switch (mapping.mapPosition(Position(line, column))) {
              MappedPosition(:final position) => [position.toString(), null],
              MappedRange(:final range) => [null, range.toString()],
            },
        mapping.mapRange(mapped).toString(),
      ],
    ];
  }
}
