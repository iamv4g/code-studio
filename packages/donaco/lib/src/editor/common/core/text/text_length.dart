import 'package:meta/meta.dart';

import '../../../../base/common/char_code.dart';
import '../position.dart';
import '../range.dart';
import '../ranges/line_range.dart';
import '../ranges/offset_range.dart';

/// Represents a non-negative length of text in terms of line and UTF-16 column
/// count.
@immutable
class const TextLength(final int lineCount, final int columnCount)
    implements Comparable<TextLength> {
  static const TextLength zero = TextLength(0, 0);

  /// The length from this one to [end], or [zero] if [end] is less.
  TextLength lengthDiffNonNegative(TextLength end) {
    if (end.isLessThan(this)) {
      return zero;
    }
    if (lineCount == end.lineCount) {
      return TextLength(0, end.columnCount - columnCount);
    } else {
      return TextLength(end.lineCount - lineCount, end.columnCount);
    }
  }

  factory betweenPositions(Position position1, Position position2) =>
      position1.lineNumber == position2.lineNumber
      ? TextLength(0, position2.column - position1.column)
      : TextLength(
          position2.lineNumber - position1.lineNumber,
          position2.column - 1,
        );

  new fromPosition(Position pos) : this(pos.lineNumber - 1, pos.column - 1);

  factory ofRange(Range range) =>
      TextLength.betweenPositions(range.startPosition, range.endPosition);

  factory ofText(String text) {
    var line = 0;
    var column = 0;
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == CharCode.lineFeed) {
        line++;
        column = 0;
      } else {
        column++;
      }
    }
    return TextLength(line, column);
  }

  factory ofSubstr(String str, OffsetRange range) =>
      TextLength.ofText(range.substring(str));

  static TextLength sum<T>(
    Iterable<T> fragments,
    TextLength Function(T fragment) getLength,
  ) => fragments.fold(zero, (acc, f) => acc.add(getLength(f)));

  bool get isZero => lineCount == 0 && columnCount == 0;

  bool isLessThan(TextLength other) => lineCount != other.lineCount
      ? lineCount < other.lineCount
      : columnCount < other.columnCount;

  bool isGreaterThan(TextLength other) => lineCount != other.lineCount
      ? lineCount > other.lineCount
      : columnCount > other.columnCount;

  bool isGreaterThanOrEqualTo(TextLength other) => lineCount != other.lineCount
      ? lineCount > other.lineCount
      : columnCount >= other.columnCount;

  @override
  bool operator ==(Object other) =>
      other is TextLength &&
      lineCount == other.lineCount &&
      columnCount == other.columnCount;

  @override
  int get hashCode => Object.hash(lineCount, columnCount);

  @override
  int compareTo(TextLength other) => lineCount != other.lineCount
      ? lineCount - other.lineCount
      : columnCount - other.columnCount;

  TextLength add(TextLength other) => other.lineCount == 0
      ? TextLength(lineCount, columnCount + other.columnCount)
      : TextLength(lineCount + other.lineCount, other.columnCount);

  Range createRange(Position startPosition) =>
      Range.fromPositions(startPosition, addToPosition(startPosition));

  Range toRange() => Range(1, 1, lineCount + 1, columnCount + 1);

  LineRange toLineRange() => LineRange.ofLength(1, lineCount + 1);

  Position addToPosition(Position position) => lineCount == 0
      ? Position(position.lineNumber, position.column + columnCount)
      : Position(position.lineNumber + lineCount, columnCount + 1);

  Range addToRange(Range range) => Range.fromPositions(
    addToPosition(range.startPosition),
    addToPosition(range.endPosition),
  );

  @override
  String toString() => '$lineCount,$columnCount';
}
