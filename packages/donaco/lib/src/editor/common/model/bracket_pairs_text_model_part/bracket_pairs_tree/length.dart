import 'dart:math' as math;

import '../../../../../base/common/strings.dart';
import '../../../core/position.dart';
import '../../../core/range.dart';
import '../../../core/text/text_length.dart';

/// 2^26: the number of columns that a length has room for.
const _kFactor = 0x4000000;

/// A non-negative length in terms of line and column count, in one number, so
/// that it does not allocate.
///
/// The upper 26 bits store the line and the lower 26 bits the column, which is
/// what a number of JavaScript can hold. The operators for bits do not give
/// the line: on the web they only know 32 bits.
extension type const Length._(int _value) {
  const new(int lineCount, int columnCount)
    : this._(lineCount * _kFactor + columnCount);

  /// The length from one place to another, which must not be before it.
  new between({
    required int startLineCount,
    required int startColumnCount,
    required int endLineCount,
    required int endColumnCount,
  }) : this(
         endLineCount - startLineCount,
         startLineCount != endLineCount
             ? endColumnCount
             : endColumnCount - startColumnCount,
       );

  /// The length of the text before [position].
  new fromPosition(Position position)
    : this(position.lineNumber - 1, position.column - 1);

  factory ofString(String text) {
    final lines = splitLines(text);
    return Length(lines.length - 1, lines.last.length);
  }

  static const zero = Length(0, 0);

  static Length sum<T>(Iterable<T> items, Length Function(T item) getLength) =>
      items.fold(zero, (sum, item) => sum.add(getLength(item)));

  /// The longer one of two lengths.
  new max(Length length1, Length length2)
    : this._(math.max(length1._value, length2._value));

  bool get isZero => _value == 0;

  int get lineCount => _value ~/ _kFactor;

  /// The number of columns in the last line.
  ///
  /// On the web `&` only looks at the lower 32 bits, which have the whole column.
  /// `%` and a difference give the same, but as a floating-point number where the
  /// length is one, from line 32 on. In a field of a [Range] V8 would then keep
  /// that field as an object of its own, for all ranges.
  int get columnCount => _value & (_kFactor - 1);

  TextLength toTextLength() => TextLength(lineCount, columnCount);

  /// The position after a text of this length.
  Position toPosition() => Position(lineCount + 1, columnCount + 1);

  /// The range from the position after this length to the one after [end].
  Range toRange(Length end) =>
      Range.fromPositions(toPosition(), end.toPosition());

  /// This length followed by [other].
  ///
  /// [10 lines, 5 columns] and [0 lines, 3 columns] are [10 lines, 8 columns].
  /// [10 lines, 5 columns] and [20 lines, 3 columns] are
  /// [30 lines, 3 columns].
  Length add(Length other) => Length._(
    other._value +
        (other._value < _kFactor ? _value : _value ~/ _kFactor * _kFactor),
  );

  /// Returns the length `result` for which `add(result)` is [end], or [zero] if
  /// there is none.
  Length lengthDiffNonNegative(Length end) {
    if (end._value <= _value) {
      return zero;
    }
    return lineCount == end.lineCount
        ? Length(0, end.columnCount - columnCount)
        : Length(end.lineCount - lineCount, end.columnCount);
  }

  bool isLessThan(Length other) => _value < other._value;

  bool isLessThanOrEqualTo(Length other) => _value <= other._value;

  bool isGreaterThan(Length other) => _value > other._value;

  bool isGreaterThanOrEqualTo(Length other) => _value >= other._value;

  int compareTo(Length other) => _value - other._value;
}
