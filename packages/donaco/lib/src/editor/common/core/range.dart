import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'position.dart';

/// A range in the editor.
/// (startLineNumber,startColumn) is <= (endLineNumber,endColumn)
///
/// It also takes the place of upstream's `IRange`, which would keep reversed
/// ends.
@immutable
class const Range._(
  int startLineNumber,
  int startColumn,
  int endLineNumber,
  int endColumn,
  bool swap,
) {
  this
    : startLineNumber = swap ? endLineNumber : startLineNumber,
      startColumn = swap ? endColumn : startColumn,
      endLineNumber = swap ? startLineNumber : endLineNumber,
      endColumn = swap ? startColumn : endColumn;

  /// Creates a range between two positions, in either order.
  const new(
    int startLineNumber,
    int startColumn,
    int endLineNumber,
    int endColumn,
  ) : this._(
        startLineNumber,
        startColumn,
        endLineNumber,
        endColumn,
        startLineNumber > endLineNumber ||
            (startLineNumber == endLineNumber && startColumn > endColumn),
      );

  /// Creates a range from one or two positions.
  new fromPositions(Position start, [Position? end])
    : this(
        start.lineNumber,
        start.column,
        (end ?? start).lineNumber,
        (end ?? start).column,
      );

  /// Creates a plain range with the ends of [range], which may be a selection.
  new lift(Range range)
    : this(
        range.startLineNumber,
        range.startColumn,
        range.endLineNumber,
        range.endColumn,
      );

  /// Line number on which the range starts (starts at 1).
  final int startLineNumber;

  /// Column on which the range starts in line [startLineNumber] (starts at 1).
  final int startColumn;

  /// Line number on which the range ends.
  final int endLineNumber;

  /// Column on which the range ends in line [endLineNumber].
  final int endColumn;

  /// Test if this range is empty.
  bool get isEmpty =>
      startLineNumber == endLineNumber && startColumn == endColumn;

  /// Test if position is in this range.
  /// If the position is at the edges, will return true.
  bool containsPosition(Position position) {
    if (position.lineNumber < startLineNumber ||
        position.lineNumber > endLineNumber) {
      return false;
    }
    if (position.lineNumber == startLineNumber &&
        position.column < startColumn) {
      return false;
    }
    if (position.lineNumber == endLineNumber && position.column > endColumn) {
      return false;
    }
    return true;
  }

  /// Test if [position] is in this range.
  /// If the position is at the edges, will return false.
  bool strictContainsPosition(Position position) {
    if (position.lineNumber < startLineNumber ||
        position.lineNumber > endLineNumber) {
      return false;
    }
    if (position.lineNumber == startLineNumber &&
        position.column <= startColumn) {
      return false;
    }
    if (position.lineNumber == endLineNumber && position.column >= endColumn) {
      return false;
    }
    return true;
  }

  /// Test if range is in this range.
  /// If the range is equal to this range, will return true.
  bool containsRange(Range range) {
    if (range.startLineNumber < startLineNumber ||
        range.endLineNumber < startLineNumber) {
      return false;
    }
    if (range.startLineNumber > endLineNumber ||
        range.endLineNumber > endLineNumber) {
      return false;
    }
    if (range.startLineNumber == startLineNumber &&
        range.startColumn < startColumn) {
      return false;
    }
    if (range.endLineNumber == endLineNumber && range.endColumn > endColumn) {
      return false;
    }
    return true;
  }

  /// Test if [range] is strictly in this range. [range] must start after and
  /// end before this range for the result to be true.
  bool strictContainsRange(Range range) {
    if (range.startLineNumber < startLineNumber ||
        range.endLineNumber < startLineNumber) {
      return false;
    }
    if (range.startLineNumber > endLineNumber ||
        range.endLineNumber > endLineNumber) {
      return false;
    }
    if (range.startLineNumber == startLineNumber &&
        range.startColumn <= startColumn) {
      return false;
    }
    if (range.endLineNumber == endLineNumber && range.endColumn >= endColumn) {
      return false;
    }
    return true;
  }

  /// A reunion of the two ranges. The smallest position will be used as the
  /// start point, and the largest one as the end point.
  Range plusRange(Range range) {
    final int startLineNumber;
    final int startColumn;
    final int endLineNumber;
    final int endColumn;

    if (range.startLineNumber < this.startLineNumber) {
      startLineNumber = range.startLineNumber;
      startColumn = range.startColumn;
    } else if (range.startLineNumber == this.startLineNumber) {
      startLineNumber = range.startLineNumber;
      startColumn = math.min(range.startColumn, this.startColumn);
    } else {
      startLineNumber = this.startLineNumber;
      startColumn = this.startColumn;
    }

    if (range.endLineNumber > this.endLineNumber) {
      endLineNumber = range.endLineNumber;
      endColumn = range.endColumn;
    } else if (range.endLineNumber == this.endLineNumber) {
      endLineNumber = range.endLineNumber;
      endColumn = math.max(range.endColumn, this.endColumn);
    } else {
      endLineNumber = this.endLineNumber;
      endColumn = this.endColumn;
    }

    return Range(startLineNumber, startColumn, endLineNumber, endColumn);
  }

  /// A intersection of the two ranges.
  Range? intersectRanges(Range range) {
    var resultStartLineNumber = startLineNumber;
    var resultStartColumn = startColumn;
    var resultEndLineNumber = endLineNumber;
    var resultEndColumn = endColumn;
    final otherStartLineNumber = range.startLineNumber;
    final otherStartColumn = range.startColumn;
    final otherEndLineNumber = range.endLineNumber;
    final otherEndColumn = range.endColumn;

    if (resultStartLineNumber < otherStartLineNumber) {
      resultStartLineNumber = otherStartLineNumber;
      resultStartColumn = otherStartColumn;
    } else if (resultStartLineNumber == otherStartLineNumber) {
      resultStartColumn = math.max(resultStartColumn, otherStartColumn);
    }

    if (resultEndLineNumber > otherEndLineNumber) {
      resultEndLineNumber = otherEndLineNumber;
      resultEndColumn = otherEndColumn;
    } else if (resultEndLineNumber == otherEndLineNumber) {
      resultEndColumn = math.min(resultEndColumn, otherEndColumn);
    }

    // Check if selection is now empty
    if (resultStartLineNumber > resultEndLineNumber) {
      return null;
    }
    if (resultStartLineNumber == resultEndLineNumber &&
        resultStartColumn > resultEndColumn) {
      return null;
    }
    return Range(
      resultStartLineNumber,
      resultStartColumn,
      resultEndLineNumber,
      resultEndColumn,
    );
  }

  /// Test if the ends of this range equal those of [range].
  ///
  /// Unlike `==`, this ignores the direction of a selection.
  bool equalsRange(Range? range) =>
      range != null &&
      startLineNumber == range.startLineNumber &&
      startColumn == range.startColumn &&
      endLineNumber == range.endLineNumber &&
      endColumn == range.endColumn;

  /// A plain range never equals a selection, which also has a direction.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Range && other.runtimeType == runtimeType && equalsRange(other);

  @override
  int get hashCode =>
      Object.hash(startLineNumber, startColumn, endLineNumber, endColumn);

  /// The end position (which will be after or equal to the start position).
  Position get endPosition => Position(endLineNumber, endColumn);

  /// The start position (which will be before or equal to the end position).
  Position get startPosition => Position(startLineNumber, startColumn);

  /// Transform to a user presentable string representation.
  @override
  String toString() =>
      '[$startLineNumber,$startColumn -> $endLineNumber,$endColumn]';

  /// Create a new range using this range's start position, and using
  /// endLineNumber and endColumn as the end position.
  Range setEndPosition(int endLineNumber, int endColumn) =>
      Range(startLineNumber, startColumn, endLineNumber, endColumn);

  /// Create a new range using this range's end position, and using
  /// startLineNumber and startColumn as the start position.
  Range setStartPosition(int startLineNumber, int startColumn) =>
      Range(startLineNumber, startColumn, endLineNumber, endColumn);

  /// Create a new empty range using this range's start position.
  Range collapseToStart() =>
      Range(startLineNumber, startColumn, startLineNumber, startColumn);

  /// Create a new empty range using this range's end position.
  Range collapseToEnd() =>
      Range(endLineNumber, endColumn, endLineNumber, endColumn);

  /// Moves the range by the given amount of lines.
  Range delta(int lineCount) => Range(
    startLineNumber + lineCount,
    startColumn,
    endLineNumber + lineCount,
    endColumn,
  );

  /// Test if this range starts and ends on the same line.
  bool get isSingleLine => startLineNumber == endLineNumber;

  /// Test if this range spans multiple lines.
  bool get spansMultipleLines => endLineNumber > startLineNumber;

  /// Test if the two ranges are touching in any way.
  bool isIntersectingOrTouching(Range range) {
    // Check if this range is before `range`
    if (endLineNumber < range.startLineNumber ||
        (endLineNumber == range.startLineNumber &&
            endColumn < range.startColumn)) {
      return false;
    }

    // Check if `range` is before this range
    if (range.endLineNumber < startLineNumber ||
        (range.endLineNumber == startLineNumber &&
            range.endColumn < startColumn)) {
      return false;
    }

    // These ranges must intersect
    return true;
  }

  /// Test if the two ranges are intersecting. If they only touch, the result
  /// will be false; upstream's comment says otherwise.
  bool isIntersecting(Range range) {
    // Check if this range is before `range`
    if (endLineNumber < range.startLineNumber ||
        (endLineNumber == range.startLineNumber &&
            endColumn <= range.startColumn)) {
      return false;
    }

    // Check if `range` is before this range
    if (range.endLineNumber < startLineNumber ||
        (range.endLineNumber == startLineNumber &&
            range.endColumn <= startColumn)) {
      return false;
    }

    // These ranges must intersect
    return true;
  }

  /// Test if the two ranges are intersecting, but not touching at all.
  bool isOnlyIntersecting(Range range) {
    // Check if this range is before `range`
    if (endLineNumber < (range.startLineNumber - 1) ||
        (endLineNumber == range.startLineNumber &&
            endColumn < (range.startColumn - 1))) {
      return false;
    }

    // Check if `range` is before this range
    if (range.endLineNumber < (startLineNumber - 1) ||
        (range.endLineNumber == startLineNumber &&
            range.endColumn < (startColumn - 1))) {
      return false;
    }

    // These ranges must intersect
    return true;
  }

  /// A function that compares ranges, useful for sorting ranges.
  /// It will first compare ranges on the startPosition and then on the
  /// endPosition.
  static int compareRangesUsingStarts(Range? a, Range? b) {
    if (a != null && b != null) {
      // Callers pass columns beyond 32 bits, which upstream wraps with `| 0`.
      final aStartLineNumber = a.startLineNumber.toSigned(32);
      final bStartLineNumber = b.startLineNumber.toSigned(32);

      if (aStartLineNumber == bStartLineNumber) {
        final aStartColumn = a.startColumn.toSigned(32);
        final bStartColumn = b.startColumn.toSigned(32);

        if (aStartColumn == bStartColumn) {
          final aEndLineNumber = a.endLineNumber.toSigned(32);
          final bEndLineNumber = b.endLineNumber.toSigned(32);

          if (aEndLineNumber == bEndLineNumber) {
            return a.endColumn.toSigned(32) - b.endColumn.toSigned(32);
          }
          return aEndLineNumber - bEndLineNumber;
        }
        return aStartColumn - bStartColumn;
      }
      return aStartLineNumber - bStartLineNumber;
    }
    final aExists = a != null ? 1 : 0;
    final bExists = b != null ? 1 : 0;
    return aExists - bExists;
  }

  /// A function that compares ranges, useful for sorting ranges.
  /// It will first compare ranges on the endPosition and then on the
  /// startPosition.
  static int compareRangesUsingEnds(Range a, Range b) {
    if (a.endLineNumber == b.endLineNumber) {
      if (a.endColumn == b.endColumn) {
        if (a.startLineNumber == b.startLineNumber) {
          return a.startColumn - b.startColumn;
        }
        return a.startLineNumber - b.startLineNumber;
      }
      return a.endColumn - b.endColumn;
    }
    return a.endLineNumber - b.endLineNumber;
  }

  Map<String, Object?> toJson() => {
    'startLineNumber': startLineNumber,
    'startColumn': startColumn,
    'endLineNumber': endLineNumber,
    'endColumn': endColumn,
  };
}
