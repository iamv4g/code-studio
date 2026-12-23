// Upstream has no test file for rangeSingleLine.ts.

import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/core/ranges/column_range.dart';
import 'package:donaco/src/editor/common/core/ranges/range_single_line.dart';
import 'package:test/test.dart';

void main() {
  test('takes a range of one line only', () {
    final single = RangeSingleLine.fromRange(const Range(2, 3, 2, 5))!;
    expect(single.lineNumber, 2);
    expect(single.columnRange, ColumnRange(3, 5));
    expect(single.toRange(), const Range(2, 3, 2, 5));

    expect(RangeSingleLine.fromRange(const Range(2, 3, 3, 5)), isNull);
  });
}
