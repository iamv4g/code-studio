/*---------------------------------------------------------------------------------------------
 *  Copyright (c) Microsoft Corporation. All rights reserved.
 *  Licensed under the MIT License. See NOTICE in the project root for license information.
 *--------------------------------------------------------------------------------------------*/

import 'dart:math' as math;

import 'position.dart';

/// A range in the editor. This interface is suitable for serialization.
abstract interface class IRange {
  /// Line number on which the range starts (starts at 1).
  int get startLineNumber;

  /// Column on which the range starts in line `startLineNumber` (starts at 1).
  int get startColumn;

  /// Line number on which the range ends.
  int get endLineNumber;

  /// Column on which the range ends in line `endLineNumber`.
  int get endColumn;
}

/// A range in the editor.
/// (startLineNumber,startColumn) is <= (endLineNumber,endColumn)
class Range implements IRange {
  Range(int startLineNumber, int startColumn, int endLineNumber, int endColumn)
    : this._(
        startLineNumber,
        startColumn,
        endLineNumber,
        endColumn,
        startLineNumber > endLineNumber ||
            (startLineNumber == endLineNumber && startColumn > endColumn),
      );

  Range._(
    int startLineNumber,
    int startColumn,
    int endLineNumber,
    int endColumn,
    bool swap,
  ) : startLineNumber = swap ? endLineNumber : startLineNumber,
      startColumn = swap ? endColumn : startColumn,
      endLineNumber = swap ? startLineNumber : endLineNumber,
      endColumn = swap ? startColumn : endColumn;

  @override
  final int startLineNumber;

  @override
  final int startColumn;

  @override
  final int endLineNumber;

  @override
  final int endColumn;

  /// Test if this range is empty.
  bool isEmpty() => isEmptyOf(this);

  /// Test if `range` is empty.
  static bool isEmptyOf(IRange range) =>
      range.startLineNumber == range.endLineNumber &&
      range.startColumn == range.endColumn;

  /// Test if position is in this range.
  /// If the position is at the edges, will return true.
  bool containsPosition(IPosition position) =>
      containsPositionOf(this, position);

  /// Test if `position` is in `range`.
  /// If the position is at the edges, will return true.
  static bool containsPositionOf(IRange range, IPosition position) {
    if (position.lineNumber < range.startLineNumber ||
        position.lineNumber > range.endLineNumber) {
      return false;
    }
    if (position.lineNumber == range.startLineNumber &&
        position.column < range.startColumn) {
      return false;
    }
    if (position.lineNumber == range.endLineNumber &&
        position.column > range.endColumn) {
      return false;
    }
    return true;
  }

  /// Test if `position` is in `range`.
  /// If the position is at the edges, will return false.
  static bool strictContainsPosition(IRange range, IPosition position) {
    if (position.lineNumber < range.startLineNumber ||
        position.lineNumber > range.endLineNumber) {
      return false;
    }
    if (position.lineNumber == range.startLineNumber &&
        position.column <= range.startColumn) {
      return false;
    }
    if (position.lineNumber == range.endLineNumber &&
        position.column >= range.endColumn) {
      return false;
    }
    return true;
  }

  /// Test if range is in this range.
  /// If the range is equal to this range, will return true.
  bool containsRange(IRange range) => containsRangeOf(this, range);

  /// Test if `otherRange` is in `range`.
  /// If the ranges are equal, will return true.
  static bool containsRangeOf(IRange range, IRange otherRange) {
    if (otherRange.startLineNumber < range.startLineNumber ||
        otherRange.endLineNumber < range.startLineNumber) {
      return false;
    }
    if (otherRange.startLineNumber > range.endLineNumber ||
        otherRange.endLineNumber > range.endLineNumber) {
      return false;
    }
    if (otherRange.startLineNumber == range.startLineNumber &&
        otherRange.startColumn < range.startColumn) {
      return false;
    }
    if (otherRange.endLineNumber == range.endLineNumber &&
        otherRange.endColumn > range.endColumn) {
      return false;
    }
    return true;
  }

  /// Test if `range` is strictly in this range. `range` must start after and
  /// end before this range for the result to be true.
  bool strictContainsRange(IRange range) => strictContainsRangeOf(this, range);

  /// Test if `otherRange` is strictly in `range` (must start after, and end
  /// before). If the ranges are equal, will return false.
  static bool strictContainsRangeOf(IRange range, IRange otherRange) {
    if (otherRange.startLineNumber < range.startLineNumber ||
        otherRange.endLineNumber < range.startLineNumber) {
      return false;
    }
    if (otherRange.startLineNumber > range.endLineNumber ||
        otherRange.endLineNumber > range.endLineNumber) {
      return false;
    }
    if (otherRange.startLineNumber == range.startLineNumber &&
        otherRange.startColumn <= range.startColumn) {
      return false;
    }
    if (otherRange.endLineNumber == range.endLineNumber &&
        otherRange.endColumn >= range.endColumn) {
      return false;
    }
    return true;
  }

  /// A reunion of the two ranges. The smallest position will be used as the
  /// start point, and the largest one as the end point.
  Range plusRange(IRange range) => plusRangeOf(this, range);

  /// A reunion of the two ranges. The smallest position will be used as the
  /// start point, and the largest one as the end point.
  static Range plusRangeOf(IRange a, IRange b) {
    final int startLineNumber;
    final int startColumn;
    final int endLineNumber;
    final int endColumn;

    if (b.startLineNumber < a.startLineNumber) {
      startLineNumber = b.startLineNumber;
      startColumn = b.startColumn;
    } else if (b.startLineNumber == a.startLineNumber) {
      startLineNumber = b.startLineNumber;
      startColumn = math.min(b.startColumn, a.startColumn);
    } else {
      startLineNumber = a.startLineNumber;
      startColumn = a.startColumn;
    }

    if (b.endLineNumber > a.endLineNumber) {
      endLineNumber = b.endLineNumber;
      endColumn = b.endColumn;
    } else if (b.endLineNumber == a.endLineNumber) {
      endLineNumber = b.endLineNumber;
      endColumn = math.max(b.endColumn, a.endColumn);
    } else {
      endLineNumber = a.endLineNumber;
      endColumn = a.endColumn;
    }

    return Range(startLineNumber, startColumn, endLineNumber, endColumn);
  }

  /// A intersection of the two ranges.
  Range? intersectRanges(IRange range) => intersectRangesOf(this, range);

  /// A intersection of the two ranges.
  static Range? intersectRangesOf(IRange a, IRange b) {
    var resultStartLineNumber = a.startLineNumber;
    var resultStartColumn = a.startColumn;
    var resultEndLineNumber = a.endLineNumber;
    var resultEndColumn = a.endColumn;
    final otherStartLineNumber = b.startLineNumber;
    final otherStartColumn = b.startColumn;
    final otherEndLineNumber = b.endLineNumber;
    final otherEndColumn = b.endColumn;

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

  /// Test if this range equals other.
  bool equalsRange(IRange? other) => equalsRangeOf(this, other);

  /// Test if range `a` equals `b`.
  static bool equalsRangeOf(IRange? a, IRange? b) {
    if (a == null && b == null) {
      return true;
    }
    return a != null &&
        b != null &&
        a.startLineNumber == b.startLineNumber &&
        a.startColumn == b.startColumn &&
        a.endLineNumber == b.endLineNumber &&
        a.endColumn == b.endColumn;
  }

  /// Return the end position (which will be after or equal to the start
  /// position).
  Position getEndPosition() => getEndPositionOf(this);

  /// Return the end position (which will be after or equal to the start
  /// position).
  static Position getEndPositionOf(IRange range) =>
      Position(range.endLineNumber, range.endColumn);

  /// Return the start position (which will be before or equal to the end
  /// position).
  Position getStartPosition() => getStartPositionOf(this);

  /// Return the start position (which will be before or equal to the end
  /// position).
  static Position getStartPositionOf(IRange range) =>
      Position(range.startLineNumber, range.startColumn);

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
  Range collapseToStart() => collapseToStartOf(this);

  /// Create a new empty range using this range's start position.
  static Range collapseToStartOf(IRange range) => Range(
    range.startLineNumber,
    range.startColumn,
    range.startLineNumber,
    range.startColumn,
  );

  /// Create a new empty range using this range's end position.
  Range collapseToEnd() => collapseToEndOf(this);

  /// Create a new empty range using this range's end position.
  static Range collapseToEndOf(IRange range) => Range(
    range.endLineNumber,
    range.endColumn,
    range.endLineNumber,
    range.endColumn,
  );

  /// Moves the range by the given amount of lines.
  Range delta(int lineCount) => Range(
    startLineNumber + lineCount,
    startColumn,
    endLineNumber + lineCount,
    endColumn,
  );

  /// Test if this range starts and ends on the same line.
  bool isSingleLine() => startLineNumber == endLineNumber;

  static Range fromPositions(IPosition start, [IPosition? end]) {
    end ??= start;
    return Range(start.lineNumber, start.column, end.lineNumber, end.column);
  }

  /// Create a `Range` from an `IRange`.
  static Range? lift(IRange? range) {
    if (range == null) {
      return null;
    }
    return Range(
      range.startLineNumber,
      range.startColumn,
      range.endLineNumber,
      range.endColumn,
    );
  }

  /// Test if `obj` is an `IRange`.
  static bool isIRange(Object? obj) => obj is IRange;

  /// Test if the two ranges are touching in any way.
  static bool areIntersectingOrTouching(IRange a, IRange b) {
    // Check if `a` is before `b`
    if (a.endLineNumber < b.startLineNumber ||
        (a.endLineNumber == b.startLineNumber && a.endColumn < b.startColumn)) {
      return false;
    }

    // Check if `b` is before `a`
    if (b.endLineNumber < a.startLineNumber ||
        (b.endLineNumber == a.startLineNumber && b.endColumn < a.startColumn)) {
      return false;
    }

    // These ranges must intersect
    return true;
  }

  /// Test if the two ranges are intersecting. If the ranges are touching it
  /// returns true.
  static bool areIntersecting(IRange a, IRange b) {
    // Check if `a` is before `b`
    if (a.endLineNumber < b.startLineNumber ||
        (a.endLineNumber == b.startLineNumber &&
            a.endColumn <= b.startColumn)) {
      return false;
    }

    // Check if `b` is before `a`
    if (b.endLineNumber < a.startLineNumber ||
        (b.endLineNumber == a.startLineNumber &&
            b.endColumn <= a.startColumn)) {
      return false;
    }

    // These ranges must intersect
    return true;
  }

  /// Test if the two ranges are intersecting, but not touching at all.
  static bool areOnlyIntersecting(IRange a, IRange b) {
    // Check if `a` is before `b`
    if (a.endLineNumber < (b.startLineNumber - 1) ||
        (a.endLineNumber == b.startLineNumber &&
            a.endColumn < (b.startColumn - 1))) {
      return false;
    }

    // Check if `b` is before `a`
    if (b.endLineNumber < (a.startLineNumber - 1) ||
        (b.endLineNumber == a.startLineNumber &&
            b.endColumn < (a.startColumn - 1))) {
      return false;
    }

    // These ranges must intersect
    return true;
  }

  /// A function that compares ranges, useful for sorting ranges.
  /// It will first compare ranges on the startPosition and then on the
  /// endPosition.
  static int compareRangesUsingStarts(IRange? a, IRange? b) {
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
  static int compareRangesUsingEnds(IRange a, IRange b) {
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

  /// Test if the range spans multiple lines.
  static bool spansMultipleLines(IRange range) =>
      range.endLineNumber > range.startLineNumber;

  Map<String, Object?> toJson() => {
    'startLineNumber': startLineNumber,
    'startColumn': startColumn,
    'endLineNumber': endLineNumber,
    'endColumn': endColumn,
  };
}
