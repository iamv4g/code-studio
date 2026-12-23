import '../range.dart';
import 'column_range.dart';

/// Represents a column range in a single line.
class const RangeSingleLine(
  /// 1-based
  final int lineNumber,
  final ColumnRange columnRange,
) {
  /// Returns null if [range] spans several lines.
  static RangeSingleLine? fromRange(Range range) => range.isSingleLine
      ? RangeSingleLine(
          range.startLineNumber,
          ColumnRange(range.startColumn, range.endColumn),
        )
      : null;

  Range toRange() => columnRange.toRange(lineNumber);
}
