// Upstream has no test file for core/ranges/rangeMapping.ts, and no file that
// imports it: the diff editor uses common/diff/rangeMapping.ts.

import 'package:donaco/donaco.dart' hide RangeMapping;
import 'package:donaco/src/editor/common/core/ranges/range_mapping.dart';
import 'package:test/test.dart';

void main() {
  // Line 2 from column 3 to 5 became two lines.
  const mapping = RangeMapping([
    SingleRangeMapping(Range(2, 3, 2, 5), Range(2, 3, 3, 2)),
  ]);

  Object mapped(Position position) => switch (mapping.mapPosition(position)) {
    MappedPosition(:final position) => position,
    MappedRange(:final range) => range,
  };

  test('mapPosition', () {
    expect(mapped(const Position(1, 9)), const Position(1, 9));
    expect(mapped(const Position(2, 2)), const Position(2, 2));
    expect(mapped(const Position(2, 3)), const Range(2, 3, 3, 2));
    expect(mapped(const Position(2, 5)), const Range(2, 3, 3, 2));
    expect(mapped(const Position(2, 6)), const Position(3, 3));
    expect(mapped(const Position(3, 4)), const Position(4, 4));
  });

  test('mapRange', () {
    expect(mapping.mapRange(const Range(1, 1, 2, 4)), const Range(1, 1, 3, 2));
    expect(mapping.mapRange(const Range(2, 4, 2, 7)), const Range(2, 3, 3, 4));
  });

  test('reverse', () {
    expect(
      mapping.reverse().mapRange(const Range(3, 3, 4, 1)),
      const Range(2, 6, 3, 1),
    );
    expect(
      mapping.mappings.single.reverse().toString(),
      '[2,3 -> 3,2] -> [2,3 -> 2,5]',
    );
  });
}
