import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../../../../base/common/errors.dart';

/// A range of offsets (0-based).
///
/// It also takes the place of upstream's `IOffsetRange`.
@immutable
class OffsetRange(final int start, final int endExclusive) {
  this {
    if (start > endExclusive) {
      throw BugIndicatingError('Invalid range: $this');
    }
  }

  /// Creates the range from 0 to [length].
  new ofLength(int length) : this(0, length);

  new ofStartAndLength(int start, int length) : this(start, start + length);

  /// Creates an empty range.
  new emptyAt(int offset) : this(offset, offset);

  /// Adds this range to [sortedRanges], and joins it with those it intersects
  /// or touches.
  void addTo(List<OffsetRange> sortedRanges) {
    var i = 0;
    while (i < sortedRanges.length && sortedRanges[i].endExclusive < start) {
      i++;
    }
    var j = i;
    while (j < sortedRanges.length && sortedRanges[j].start <= endExclusive) {
      j++;
    }
    if (i == j) {
      sortedRanges.insert(i, this);
    } else {
      final start = math.min(this.start, sortedRanges[i].start);
      final end = math.max(endExclusive, sortedRanges[j - 1].endExclusive);
      sortedRanges.replaceRange(i, j, [OffsetRange(start, end)]);
    }
  }

  /// Creates a range, or returns null if [start] is after [endExclusive].
  static OffsetRange? tryCreate(int start, int endExclusive) =>
      start > endExclusive ? null : OffsetRange(start, endExclusive);

  bool get isEmpty => start == endExclusive;

  OffsetRange delta(int offset) =>
      OffsetRange(start + offset, endExclusive + offset);

  OffsetRange deltaStart(int offset) =>
      OffsetRange(start + offset, endExclusive);

  OffsetRange deltaEnd(int offset) => OffsetRange(start, endExclusive + offset);

  int get length => endExclusive - start;

  @override
  String toString() => '[$start, $endExclusive)';

  @override
  bool operator ==(Object other) =>
      other is OffsetRange &&
      start == other.start &&
      endExclusive == other.endExclusive;

  @override
  int get hashCode => Object.hash(start, endExclusive);

  bool containsRange(OffsetRange other) =>
      start <= other.start && other.endExclusive <= endExclusive;

  bool contains(int offset) => start <= offset && offset < endExclusive;

  /// for all numbers n: range1.contains(n) or range2.contains(n) =>
  /// range1.join(range2).contains(n)
  /// The joined range is the smallest range that contains both ranges.
  OffsetRange join(OffsetRange other) => OffsetRange(
    math.min(start, other.start),
    math.max(endExclusive, other.endExclusive),
  );

  /// for all numbers n: range1.contains(n) and range2.contains(n) <=>
  /// range1.intersect(range2).contains(n)
  ///
  /// The resulting range is empty if the ranges do not intersect, but touch.
  /// If the ranges don't even touch, the result is null.
  OffsetRange? intersect(OffsetRange other) => tryCreate(
    math.max(start, other.start),
    math.min(endExclusive, other.endExclusive),
  );

  int intersectionLength(OffsetRange range) {
    final start = math.max(this.start, range.start);
    final end = math.min(endExclusive, range.endExclusive);
    return math.max(0, end - start);
  }

  /// `a.intersects(b)` iff there exists a number n so that `a.contains(n)` and
  /// `b.contains(n)`.
  /// Warning: If one range is empty, this method returns always false.
  bool intersects(OffsetRange other) {
    final start = math.max(this.start, other.start);
    final end = math.min(endExclusive, other.endExclusive);
    return start < end;
  }

  bool intersectsOrTouches(OffsetRange other) {
    final start = math.max(this.start, other.start);
    final end = math.min(endExclusive, other.endExclusive);
    return start <= end;
  }

  bool isBefore(OffsetRange other) => endExclusive <= other.start;

  bool isAfter(OffsetRange other) => start >= other.endExclusive;

  /// The elements of [list] in this range.
  ///
  /// As in JavaScript, offsets after the end are cut and negative ones count
  /// from the end.
  List<T> slice<T>(List<T> list) {
    int index(int offset) => offset < 0
        ? math.max(0, list.length + offset)
        : math.min(offset, list.length);
    final from = index(start);
    return list.sublist(from, math.max(from, index(endExclusive)));
  }

  /// The part of [text] in this range. Offsets outside of it are cut.
  String substring(String text) => text.substring(
    start.clamp(0, text.length),
    endExclusive.clamp(0, text.length),
  );

  /// Returns the given value if it is contained in this instance, otherwise
  /// the closest value that is contained.
  /// The range must not be empty.
  int clip(int value) {
    if (isEmpty) {
      throw BugIndicatingError('Invalid clipping range: $this');
    }
    return math.max(start, math.min(endExclusive - 1, value));
  }

  /// Returns `r := value + k * length` such that `r` is contained in this
  /// range.
  /// The range must not be empty.
  ///
  /// E.g. `[5, 10).clipCyclic(10) == 5`, `[5, 10).clipCyclic(11) == 6` and
  /// `[5, 10).clipCyclic(4) == 9`.
  ///
  /// As upstream, it returns [endExclusive] for a value that is a multiple of
  /// [length] before [start]: `[5, 10).clipCyclic(0) == 10`.
  int clipCyclic(int value) {
    if (isEmpty) {
      throw BugIndicatingError('Invalid clipping range: $this');
    }
    if (value < start) {
      return endExclusive - ((start - value) % length);
    }
    if (value >= endExclusive) {
      return start + ((value - start) % length);
    }
    return value;
  }

  List<T> map<T>(T Function(int offset) f) => [
    for (var i = start; i < endExclusive; i++) f(i),
  ];

  void forEach(void Function(int offset) f) {
    for (var i = start; i < endExclusive; i++) {
      f(i);
    }
  }

  /// this: [5, 10), range: [10, 15) => [5, 15)
  /// Throws if the ranges are not touching.
  OffsetRange joinRightTouching(OffsetRange range) {
    if (endExclusive != range.start) {
      throw BugIndicatingError('Invalid join: $this and $range');
    }
    return OffsetRange(start, range.endExclusive);
  }

  /// Moves both ends outwards. [marginEnd] defaults to [marginStart].
  OffsetRange withMargin(int marginStart, [int? marginEnd]) => OffsetRange(
    start - marginStart,
    endExclusive + (marginEnd ?? marginStart),
  );
}

class OffsetRangeSet {
  final List<OffsetRange> _sortedRanges = [];

  List<OffsetRange> get ranges => [..._sortedRanges];

  void addRange(OffsetRange range) => range.addTo(_sortedRanges);

  @override
  String toString() => _sortedRanges.join(', ');

  /// Returns if there is a value that is contained in this instance and the
  /// given range.
  bool intersectsStrict(OffsetRange other) {
    // TODO use binary search
    var i = 0;
    while (i < _sortedRanges.length &&
        _sortedRanges[i].endExclusive <= other.start) {
      i++;
    }
    return i < _sortedRanges.length &&
        _sortedRanges[i].start < other.endExclusive;
  }

  OffsetRangeSet intersectWithRange(OffsetRange other) {
    // TODO use binary search + slice
    final result = OffsetRangeSet();
    for (final range in _sortedRanges) {
      if (range.intersect(other) case final intersection?) {
        result.addRange(intersection);
      }
    }
    return result;
  }

  int intersectWithRangeLength(OffsetRange other) =>
      intersectWithRange(other).length;

  int get length => _sortedRanges.fold(0, (sum, range) => sum + range.length);
}
