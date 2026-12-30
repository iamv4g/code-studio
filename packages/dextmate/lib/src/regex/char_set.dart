import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';

/// The last code point of Unicode.
const kMaxCodePoint = 0x10ffff;

/// A set of code points.
///
/// It is made of ranges that are sorted and neither overlap nor touch: the
/// first and the last code point of each, one after the other.
@immutable
class CharSet._(final Uint32List _ranges) {
  /// Creates the set of all code points in [ranges], pairs of a first and a last
  /// code point in any order.
  factory(Iterable<(int, int)> ranges) {
    final sorted = [...ranges]..sort((a, b) => a.$1 - b.$1);
    final result = <int>[];
    for (final (first, last) in sorted) {
      if (result.isNotEmpty && first <= result.last + 1) {
        result.last = math.max(result.last, last);
      } else {
        result
          ..add(first)
          ..add(last);
      }
    }
    return CharSet._(Uint32List.fromList(result));
  }

  /// The set with these [bounds].
  new ofBounds(Uint32List bounds) : this._(bounds);

  new range(int first, int last) : this._(Uint32List.fromList([first, last]));

  new single(int codePoint) : this.range(codePoint, codePoint);

  static final empty = CharSet._(Uint32List(0));
  static final any = CharSet.range(0, kMaxCodePoint);

  bool get isEmpty => _ranges.isEmpty;

  /// The first and the last code point of each range, one after the other. Nobody may
  /// change them.
  Uint32List get bounds => _ranges;

  /// The code points as pairs of the first and the last of each range.
  Iterable<(int, int)> get ranges sync* {
    for (var i = 0; i < _ranges.length; i += 2) {
      yield (_ranges[i], _ranges[i + 1]);
    }
  }

  /// The only code point of this set, or null if it has none or several.
  int? get single => switch (_ranges) {
    [final first, final last] when first == last => first,
    _ => null,
  };

  bool contains(int codePoint) {
    var low = 0;
    var high = _ranges.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_ranges[middle] <= codePoint) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    // After the first code point of a range, or on the last one of it.
    return low.isOdd || (low != 0 && _ranges[low - 1] == codePoint);
  }

  CharSet operator |(CharSet other) {
    final a = _ranges;
    final b = other._ranges;
    if (a.isEmpty) return other;
    if (b.isEmpty) return this;
    final result = Uint32List(a.length + b.length);
    var length = 0;
    for (var i = 0, j = 0; i < a.length || j < b.length;) {
      final int first;
      final int last;
      if (j == b.length || (i < a.length && a[i] <= b[j])) {
        first = a[i];
        last = a[i + 1];
        i += 2;
      } else {
        first = b[j];
        last = b[j + 1];
        j += 2;
      }
      if (length != 0 && first <= result[length - 1] + 1) {
        result[length - 1] = math.max(result[length - 1], last);
      } else {
        result[length++] = first;
        result[length++] = last;
      }
    }
    return CharSet._(result.sublist(0, length));
  }

  CharSet operator &(CharSet other) {
    final a = _ranges;
    final b = other._ranges;
    final result = <int>[];
    for (var i = 0, j = 0; i < a.length && j < b.length;) {
      final first = math.max(a[i], b[j]);
      final last = math.min(a[i + 1], b[j + 1]);
      if (first <= last) {
        result
          ..add(first)
          ..add(last);
      }
      if (a[i + 1] < b[j + 1]) {
        i += 2;
      } else {
        j += 2;
      }
    }
    return CharSet._(Uint32List.fromList(result));
  }

  /// All code points that are not in this set.
  CharSet operator ~() {
    final ranges = _ranges;
    final result = Uint32List(ranges.length + 2);
    var length = 0;
    var next = 0;
    for (var i = 0; i < ranges.length; i += 2) {
      if (ranges[i] > next) {
        result[length++] = next;
        result[length++] = ranges[i] - 1;
      }
      next = ranges[i + 1] + 1;
    }
    if (next <= kMaxCodePoint) {
      result[length++] = next;
      result[length++] = kMaxCodePoint;
    }
    return CharSet._(result.sublist(0, length));
  }

  /// Whether the set has a code point from [first] to [last].
  bool hasAnyOf(int first, int last) {
    final range = _rangeFrom(first);
    return range != null && range.$1 <= last;
  }

  /// Whether the set has all code points from [first] to [last].
  bool hasAllOf(int first, int last) {
    final range = _rangeFrom(first);
    return range != null && range.$1 <= first && range.$2 >= last;
  }

  /// The first range that does not end before [codePoint].
  (int, int)? _rangeFrom(int codePoint) {
    for (final range in ranges) {
      if (range.$2 >= codePoint) return range;
    }
    return null;
  }

  /// What a machine needs of this set.
  late final CharTable table = CharTable._(this);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! CharSet || other._ranges.length != _ranges.length) {
      return false;
    }
    for (var i = 0; i < _ranges.length; i++) {
      if (_ranges[i] != other._ranges[i]) return false;
    }
    return true;
  }

  @override
  late final int hashCode = Object.hashAll(_ranges);

  @override
  String toString() => [
    for (final (first, last) in ranges)
      first == last
          ? first.toRadixString(16)
          : '${first.toRadixString(16)}-${last.toRadixString(16)}',
  ].join(' ');
}

/// A [CharSet] made for quick questions.
class CharTable._(final CharSet set) {
  /// One byte for each character of ASCII.
  final Uint8List ascii = _bytesOf(set, 0, 128);

  final bool _hasNoOther = !set.hasAnyOf(0x80, kMaxCodePoint);
  final bool _hasAllOther = set.hasAllOf(0x80, kMaxCodePoint);

  /// One byte for each 256 code points, made when one of them is asked for.
  final Map<int, Uint8List> _pages = {};

  /// One byte for each of [count] code points from [first] on, 1 for those of
  /// [set].
  static Uint8List _bytesOf(CharSet set, int first, int count) {
    final result = Uint8List(count);
    final part = set & CharSet.range(first, first + count - 1);
    for (final (from, to) in part.ranges) {
      result.fillRange(from - first, to - first + 1, 1);
    }
    return result;
  }

  /// Whether the set has [codePoint], which is not in ASCII.
  bool hasOther(int codePoint) {
    if (_hasNoOther) return false;
    if (_hasAllOther) return true;
    final page = _pages[codePoint >> 8] ??= _bytesOf(
      set,
      codePoint & ~0xff,
      256,
    );
    return page[codePoint & 0xff] != 0;
  }
}
