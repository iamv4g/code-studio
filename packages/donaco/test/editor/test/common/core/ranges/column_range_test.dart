// Upstream has no test file for columnRange.ts.

import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/core/ranges/column_range.dart';
import 'package:donaco/src/editor/common/core/ranges/offset_range.dart';
import 'package:test/test.dart';

void main() {
  test('starts one higher than a range of offsets', () {
    final columns = ColumnRange.fromOffsetRange(OffsetRange(0, 4));
    expect(columns, ColumnRange(1, 5));
    expect(columns.toZeroBasedOffsetRange(), OffsetRange(0, 4));
    expect(columns.toRange(3), const Range(3, 1, 3, 5));
  });

  test('rejects reversed ends', () {
    expect(ColumnRange(2, 2).startColumn, 2);
    expect(
      () => ColumnRange(3, 2),
      throwsA(
        isA<BugIndicatingError>().having(
          (e) => e.message,
          'message',
          'startColumn 3 cannot be after endColumnExclusive 2',
        ),
      ),
    );
  });

  test('is a value', () {
    expect(ColumnRange(1, 3).hashCode, ColumnRange(1, 3).hashCode);
    expect(ColumnRange(1, 3), isNot(ColumnRange(1, 4)));
    expect(ColumnRange(1, 3), isNot(ColumnRange(2, 3)));
    expect(ColumnRange(1, 3), isNot(OffsetRange(1, 3)));
  });
}
