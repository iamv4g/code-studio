import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../../../../base/common/arrays_find.dart';
import '../../../../base/common/errors.dart';
import '../../../../base/common/js_number.dart';
import '../range.dart';
import 'offset_range.dart';

/// A range of lines (1-based).
@immutable
class LineRange(
  /// The start line number.
  final int startLineNumber,

  /// The end line number (exclusive).
  final int endLineNumberExclusive,
) {
  this {
    if (startLineNumber > endLineNumberExclusive) {
      throw BugIndicatingError(
        'startLineNumber $startLineNumber cannot be after '
        'endLineNumberExclusive $endLineNumberExclusive',
      );
    }
  }

  new ofLength(int startLineNumber, int length)
    : this(startLineNumber, startLineNumber + length);

  new fromRange(Range range) : this(range.startLineNumber, range.endLineNumber);

  new fromRangeInclusive(Range range)
    : this(range.startLineNumber, range.endLineNumber + 1);

  static int compareByStart(LineRange a, LineRange b) =>
      a.startLineNumber - b.startLineNumber;

  /// The parts of this range that are not in [other].
  List<LineRange> subtract(LineRange? other) {
    if (other == null) {
      return [this];
    }
    if (startLineNumber < other.startLineNumber &&
        other.endLineNumberExclusive < endLineNumberExclusive) {
      return [
        LineRange(startLineNumber, other.startLineNumber),
        LineRange(other.endLineNumberExclusive, endLineNumberExclusive),
      ];
    } else if (other.startLineNumber <= startLineNumber &&
        endLineNumberExclusive <= other.endLineNumberExclusive) {
      return [];
    } else if (other.endLineNumberExclusive < endLineNumberExclusive) {
      return [
        LineRange(
          math.max(other.endLineNumberExclusive, startLineNumber),
          endLineNumberExclusive,
        ),
      ];
    } else {
      return [
        LineRange(
          startLineNumber,
          math.min(other.startLineNumber, endLineNumberExclusive),
        ),
      ];
    }
  }

  /// Joins [lineRanges], a list of lists of sorted line ranges.
  static List<LineRange> joinMany(List<List<LineRange>> lineRanges) {
    if (lineRanges.isEmpty) {
      return [];
    }
    var result = LineRangeSet([...lineRanges[0]]);
    for (var i = 1; i < lineRanges.length; i++) {
      result = result.getUnion(LineRangeSet([...lineRanges[i]]));
    }
    return result.ranges;
  }

  /// The smallest range that contains all [lineRanges], of which there must be
  /// one at least.
  factory joinAll(List<LineRange> lineRanges) {
    if (lineRanges.isEmpty) {
      throw BugIndicatingError('lineRanges cannot be empty');
    }
    var startLineNumber = lineRanges[0].startLineNumber;
    var endLineNumberExclusive = lineRanges[0].endLineNumberExclusive;
    for (var i = 1; i < lineRanges.length; i++) {
      startLineNumber = math.min(
        startLineNumber,
        lineRanges[i].startLineNumber,
      );
      endLineNumberExclusive = math.max(
        endLineNumberExclusive,
        lineRanges[i].endLineNumberExclusive,
      );
    }
    return LineRange(startLineNumber, endLineNumberExclusive);
  }

  /// Reads what [serialize] returned, also after a trip through JSON.
  new deserialize(List<Object?> lineRange)
    : this(lineRange[0]! as int, lineRange[1]! as int);

  /// Indicates if this line range contains the given line number.
  bool contains(int lineNumber) =>
      startLineNumber <= lineNumber && lineNumber < endLineNumberExclusive;

  bool containsRange(LineRange range) =>
      startLineNumber <= range.startLineNumber &&
      range.endLineNumberExclusive <= endLineNumberExclusive;

  /// Indicates if this line range is empty.
  bool get isEmpty => startLineNumber == endLineNumberExclusive;

  /// Moves this line range by the given offset of line numbers.
  LineRange delta(int offset) =>
      LineRange(startLineNumber + offset, endLineNumberExclusive + offset);

  LineRange deltaLength(int offset) =>
      LineRange(startLineNumber, endLineNumberExclusive + offset);

  /// The number of lines this line range spans.
  int get length => endLineNumberExclusive - startLineNumber;

  /// Creates a line range that combines this and the given line range.
  LineRange join(LineRange other) => LineRange(
    math.min(startLineNumber, other.startLineNumber),
    math.max(endLineNumberExclusive, other.endLineNumberExclusive),
  );

  @override
  String toString() => '[$startLineNumber,$endLineNumberExclusive)';

  /// The resulting range is empty if the ranges do not intersect, but touch.
  /// If the ranges don't even touch, the result is null.
  LineRange? intersect(LineRange other) {
    final startLineNumber = math.max(
      this.startLineNumber,
      other.startLineNumber,
    );
    final endLineNumberExclusive = math.min(
      this.endLineNumberExclusive,
      other.endLineNumberExclusive,
    );
    if (startLineNumber <= endLineNumberExclusive) {
      return LineRange(startLineNumber, endLineNumberExclusive);
    }
    return null;
  }

  bool intersectsStrict(LineRange other) =>
      startLineNumber < other.endLineNumberExclusive &&
      other.startLineNumber < endLineNumberExclusive;

  bool intersectsOrTouches(LineRange other) =>
      startLineNumber <= other.endLineNumberExclusive &&
      other.startLineNumber <= endLineNumberExclusive;

  @override
  bool operator ==(Object other) =>
      other is LineRange &&
      startLineNumber == other.startLineNumber &&
      endLineNumberExclusive == other.endLineNumberExclusive;

  @override
  int get hashCode => Object.hash(startLineNumber, endLineNumberExclusive);

  /// Returns null if this line range is empty.
  Range? toInclusiveRange() => isEmpty
      ? null
      : Range(startLineNumber, 1, endLineNumberExclusive - 1, kMaxSafeInteger);

  /// Using this function is discouraged because it might lead to bugs: The end
  /// position is not guaranteed to be a valid position!
  Range toExclusiveRange() =>
      Range(startLineNumber, 1, endLineNumberExclusive, 1);

  List<T> mapToLineArray<T>(T Function(int lineNumber) f) => [
    for (
      var lineNumber = startLineNumber;
      lineNumber < endLineNumberExclusive;
      lineNumber++
    )
      f(lineNumber),
  ];

  void forEach(void Function(int lineNumber) f) {
    for (
      var lineNumber = startLineNumber;
      lineNumber < endLineNumberExclusive;
      lineNumber++
    ) {
      f(lineNumber);
    }
  }

  /// The two ends, for a saved state that becomes JSON.
  List<int> serialize() => [startLineNumber, endLineNumberExclusive];

  /// Converts this 1-based line range to a 0-based offset range (subtracts
  /// 1!).
  OffsetRange toOffsetRange() =>
      OffsetRange(startLineNumber - 1, endLineNumberExclusive - 1);

  int distanceToRange(LineRange other) {
    if (endLineNumberExclusive <= other.startLineNumber) {
      return other.startLineNumber - endLineNumberExclusive;
    }
    if (other.endLineNumberExclusive <= startLineNumber) {
      return startLineNumber - other.endLineNumberExclusive;
    }
    return 0;
  }

  /// As upstream, a line after the range is one closer than a line before it:
  /// the distance of `[2,4)` to line 4 is 0, that to line 1 is 1.
  int distanceToLine(int lineNumber) {
    if (contains(lineNumber)) {
      return 0;
    }
    if (lineNumber < startLineNumber) {
      return startLineNumber - lineNumber;
    }
    return lineNumber - endLineNumberExclusive;
  }

  LineRange addMargin(int marginTop, int marginBottom) => LineRange(
    startLineNumber - marginTop,
    endLineNumberExclusive + marginBottom,
  );
}

class LineRangeSet([
  /// Sorted by start line number.
  /// No two line ranges are touching or intersecting.
  ///
  /// The set keeps this list and changes it.
  List<LineRange>? normalizedRanges,
]) {
  final List<LineRange> _normalizedRanges = normalizedRanges ?? [];

  /// The ranges, which later calls of [addRange] change.
  List<LineRange> get ranges => _normalizedRanges;

  void addRange(LineRange range) {
    if (range.length == 0) {
      return;
    }

    // Idea: Find joinRange such that:
    // replaceRange = _normalizedRanges.replaceRange(joinRange, range.joinAll(joinRange.map(idx => this._normalizedRanges[idx])))

    // idx of first element that touches range or that is after range
    final joinRangeStartIdx = findFirstIdxMonotonousOrArrLen(
      _normalizedRanges,
      (r) => r.endLineNumberExclusive >= range.startLineNumber,
    );
    // idx of element after { last element that touches range or that is before range }
    final joinRangeEndIdxExclusive =
        findLastIdxMonotonous(
          _normalizedRanges,
          (r) => r.startLineNumber <= range.endLineNumberExclusive,
        ) +
        1;

    if (joinRangeStartIdx == joinRangeEndIdxExclusive) {
      // If there is no element that touches range, then joinRangeStartIdx === joinRangeEndIdxExclusive and that value is the index of the element after range
      _normalizedRanges.insert(joinRangeStartIdx, range);
    } else if (joinRangeStartIdx == joinRangeEndIdxExclusive - 1) {
      // Else, there is an element that touches range and in this case it is both the first and last element. Thus we can replace it
      final joinRange = _normalizedRanges[joinRangeStartIdx];
      _normalizedRanges[joinRangeStartIdx] = joinRange.join(range);
    } else {
      // First and last element are different - we need to replace the entire range
      final joinRange = _normalizedRanges[joinRangeStartIdx]
          .join(_normalizedRanges[joinRangeEndIdxExclusive - 1])
          .join(range);
      _normalizedRanges.replaceRange(
        joinRangeStartIdx,
        joinRangeEndIdxExclusive,
        [joinRange],
      );
    }
  }

  bool contains(int lineNumber) {
    final rangeThatStartsBeforeEnd = findLastMonotonous(
      _normalizedRanges,
      (r) => r.startLineNumber <= lineNumber,
    );
    return rangeThatStartsBeforeEnd != null &&
        rangeThatStartsBeforeEnd.endLineNumberExclusive > lineNumber;
  }

  bool intersects(LineRange range) {
    final rangeThatStartsBeforeEnd = findLastMonotonous(
      _normalizedRanges,
      (r) => r.startLineNumber < range.endLineNumberExclusive,
    );
    return rangeThatStartsBeforeEnd != null &&
        rangeThatStartsBeforeEnd.endLineNumberExclusive > range.startLineNumber;
  }

  /// Returns this set or [other] itself if the other one is empty.
  LineRangeSet getUnion(LineRangeSet other) {
    if (_normalizedRanges.isEmpty) {
      return other;
    }
    if (other._normalizedRanges.isEmpty) {
      return this;
    }

    final result = <LineRange>[];
    var i1 = 0;
    var i2 = 0;
    LineRange? current;
    while (i1 < _normalizedRanges.length ||
        i2 < other._normalizedRanges.length) {
      final LineRange next;
      if (i1 < _normalizedRanges.length &&
          i2 < other._normalizedRanges.length) {
        final lineRange1 = _normalizedRanges[i1];
        final lineRange2 = other._normalizedRanges[i2];
        if (lineRange1.startLineNumber < lineRange2.startLineNumber) {
          next = lineRange1;
          i1++;
        } else {
          next = lineRange2;
          i2++;
        }
      } else if (i1 < _normalizedRanges.length) {
        next = _normalizedRanges[i1];
        i1++;
      } else {
        next = other._normalizedRanges[i2];
        i2++;
      }

      if (current == null) {
        current = next;
      } else {
        if (current.endLineNumberExclusive >= next.startLineNumber) {
          // merge
          current = LineRange(
            current.startLineNumber,
            math.max(
              current.endLineNumberExclusive,
              next.endLineNumberExclusive,
            ),
          );
        } else {
          // push
          result.add(current);
          current = next;
        }
      }
    }
    if (current != null) {
      result.add(current);
    }
    return LineRangeSet(result);
  }

  /// Subtracts all ranges in this set from [range] and returns the result.
  LineRangeSet subtractFrom(LineRange range) {
    // idx of first element that touches range or that is after range
    final joinRangeStartIdx = findFirstIdxMonotonousOrArrLen(
      _normalizedRanges,
      (r) => r.endLineNumberExclusive >= range.startLineNumber,
    );
    // idx of element after { last element that touches range or that is before range }
    final joinRangeEndIdxExclusive =
        findLastIdxMonotonous(
          _normalizedRanges,
          (r) => r.startLineNumber <= range.endLineNumberExclusive,
        ) +
        1;

    if (joinRangeStartIdx == joinRangeEndIdxExclusive) {
      return LineRangeSet([range]);
    }

    final result = <LineRange>[];
    var startLineNumber = range.startLineNumber;
    for (var i = joinRangeStartIdx; i < joinRangeEndIdxExclusive; i++) {
      final r = _normalizedRanges[i];
      if (r.startLineNumber > startLineNumber) {
        result.add(LineRange(startLineNumber, r.startLineNumber));
      }
      startLineNumber = r.endLineNumberExclusive;
    }
    if (startLineNumber < range.endLineNumberExclusive) {
      result.add(LineRange(startLineNumber, range.endLineNumberExclusive));
    }

    return LineRangeSet(result);
  }

  @override
  String toString() => _normalizedRanges.join(', ');

  LineRangeSet getIntersection(LineRangeSet other) {
    final result = <LineRange>[];

    var i1 = 0;
    var i2 = 0;
    while (i1 < _normalizedRanges.length &&
        i2 < other._normalizedRanges.length) {
      final r1 = _normalizedRanges[i1];
      final r2 = other._normalizedRanges[i2];

      if (r1.intersect(r2) case final i? when !i.isEmpty) {
        result.add(i);
      }

      if (r1.endLineNumberExclusive < r2.endLineNumberExclusive) {
        i1++;
      } else {
        i2++;
      }
    }

    return LineRangeSet(result);
  }

  LineRangeSet getWithDelta(int value) =>
      LineRangeSet([for (final r in _normalizedRanges) r.delta(value)]);
}
