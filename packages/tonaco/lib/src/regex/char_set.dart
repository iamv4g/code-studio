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
        if (last > result.last) result.last = last;
      } else {
        result
          ..add(first)
          ..add(last);
      }
    }
    return CharSet._(Uint32List.fromList(result));
  }

  new range(int first, int last) : this._(Uint32List.fromList([first, last]));

  new single(int codePoint) : this.range(codePoint, codePoint);

  static final empty = CharSet._(Uint32List(0));
  static final any = CharSet.range(0, kMaxCodePoint);

  bool get isEmpty => _ranges.isEmpty;

  /// The code points as pairs of the first and the last of each range.
  Iterable<(int, int)> get ranges sync* {
    for (var i = 0; i < _ranges.length; i += 2) {
      yield (_ranges[i], _ranges[i + 1]);
    }
  }

  /// The only code point of this set, or null if it has none or several.
  int? get single =>
      _ranges.length == 2 && _ranges[0] == _ranges[1] ? _ranges[0] : null;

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
    return low.isOdd || (low > 0 && _ranges[low - 1] == codePoint);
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
      if (length > 0 && first <= result[length - 1] + 1) {
        if (last > result[length - 1]) result[length - 1] = last;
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
      final first = a[i] > b[j] ? a[i] : b[j];
      final last = a[i + 1] < b[j + 1] ? a[i + 1] : b[j + 1];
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
  bool hasAnyOf(int first, int last) =>
      contains(first) || _nextStart(first) <= last;

  /// Whether the set has all code points from [first] to [last].
  bool hasAllOf(int first, int last) =>
      contains(first) && _rangeEnd(first) >= last;

  /// The start of the first range behind [codePoint], or beyond all code points.
  int _nextStart(int codePoint) {
    for (var i = 0; i < _ranges.length; i += 2) {
      if (_ranges[i] > codePoint) return _ranges[i];
    }
    return kMaxCodePoint + 1;
  }

  /// The end of the range that has [codePoint].
  int _rangeEnd(int codePoint) {
    for (var i = 1; i < _ranges.length; i += 2) {
      if (_ranges[i] >= codePoint) return _ranges[i];
    }
    return kMaxCodePoint;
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
class CharTable._(final CharSet _set) {
  /// One byte for each character of ASCII.
  final Uint8List ascii = _asciiOf(_set);

  final bool _hasNoOther = !_set.hasAnyOf(0x80, kMaxCodePoint);
  final bool _hasAllOther = _set.hasAllOf(0x80, kMaxCodePoint);

  /// One byte for each 256 code points, made when one of them is asked for.
  final Map<int, Uint8List> _pages = {};

  static Uint8List _asciiOf(CharSet set) {
    final result = Uint8List(128);
    for (final (first, last) in set.ranges) {
      if (first >= 128) break;
      result.fillRange(first, last < 128 ? last + 1 : 128, 1);
    }
    return result;
  }

  /// Whether the set has [codePoint], which is not in ASCII.
  bool hasOther(int codePoint) {
    if (_hasNoOther) return false;
    if (_hasAllOther) return true;
    final page = _pages[codePoint >> 8] ??= _makePage(codePoint & ~0xff);
    return page[codePoint & 0xff] != 0;
  }

  Uint8List _makePage(int first) => Uint8List.fromList([
    for (var i = 0; i < 256; i++) _set.contains(first + i) ? 1 : 0,
  ]);
}
