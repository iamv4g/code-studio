import 'package:meta/meta.dart';

import '../../../../base/common/errors.dart';
import '../range.dart';
import 'offset_range.dart';

/// Represents a 1-based range of columns.
/// Use [OffsetRange] to represent a 0-based range.
@immutable
class ColumnRange(
  /// 1-based
  final int startColumn,
  final int endColumnExclusive,
) {
  this {
    if (startColumn > endColumnExclusive) {
      throw BugIndicatingError(
        'startColumn $startColumn cannot be after endColumnExclusive '
        '$endColumnExclusive',
      );
    }
  }

  new fromOffsetRange(OffsetRange offsetRange)
    : this(offsetRange.start + 1, offsetRange.endExclusive + 1);

  Range toRange(int lineNumber) =>
      Range(lineNumber, startColumn, lineNumber, endColumnExclusive);

  @override
  bool operator ==(Object other) =>
      other is ColumnRange &&
      startColumn == other.startColumn &&
      endColumnExclusive == other.endColumnExclusive;

  @override
  int get hashCode => Object.hash(startColumn, endColumnExclusive);

  OffsetRange toZeroBasedOffsetRange() =>
      OffsetRange(startColumn - 1, endColumnExclusive - 1);
}
