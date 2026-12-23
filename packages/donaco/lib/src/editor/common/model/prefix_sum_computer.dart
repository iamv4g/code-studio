import 'dart:math' as math;
import 'dart:typed_data';

import '../../../base/common/uint.dart';

/// The value that a sum ends in, and how far the sum goes into it.
typedef PrefixSumIndexOfResult = ({int index, int remainder});

/// Values, such as the lengths of lines, and the sums of the first of them.
///
/// It computes a sum when it is asked for, and keeps it until a value before it
/// changes.
class PrefixSumComputer(
  /// The value at each index.
  var Uint32List _values,
) {
  /// The sum of the values up to each index, with the value there.
  Uint32List _prefixSum = Uint32List(_values.length);

  /// The sums up to this index can be trusted.
  int _validIndex = -1;

  int get count => _values.length;

  /// Returns whether something has changed.
  bool insertValues(int insertIndex, Uint32List insertValues) {
    if (insertValues.isEmpty) {
      return false;
    }
    _replaceValues(insertIndex, insertIndex, insertValues);
    return true;
  }

  /// Returns whether something has changed.
  bool setValue(int index, int value) {
    value = toUint32(value);
    if (_values[index] == value) {
      return false;
    }
    _values[index] = value;
    _validIndex = math.min(_validIndex, index - 1);
    return true;
  }

  /// Returns whether something has changed.
  bool removeValues(int startIndex, int count) {
    if (startIndex >= _values.length || count <= 0) {
      return false;
    }
    _replaceValues(
      startIndex,
      math.min(startIndex + count, _values.length),
      Uint32List(0),
    );
    return true;
  }

  void _replaceValues(int start, int end, Uint32List values) {
    final newEnd = start + values.length;
    final length = _values.length - (end - start) + values.length;
    _values = Uint32List(length)
      ..setRange(0, start, _values)
      ..setRange(start, newEnd, values)
      ..setRange(newEnd, length, _values, end);

    _validIndex = math.min(_validIndex, start - 1);
    _prefixSum = Uint32List(length)..setRange(0, _validIndex + 1, _prefixSum);
  }

  /// The sum of all values.
  int get totalSum => _values.isEmpty ? 0 : getPrefixSum(_values.length - 1);

  /// Returns the sum of the values up to [index], with the value there. An
  /// [index] after the last value gives the sum of all.
  int getPrefixSum(int index) {
    if (index < 0) {
      return 0;
    }
    index = math.min(index, _values.length - 1);
    for (var i = _validIndex + 1; i <= index; i++) {
      _prefixSum[i] = (i == 0 ? 0 : _prefixSum[i - 1]) + _values[i];
    }
    _validIndex = math.max(_validIndex, index);
    return _prefixSum[index];
  }

  PrefixSumIndexOfResult getIndexOf(int sum) {
    // Compute all sums (to get a fully valid prefixSum)
    totalSum;

    var low = 0;
    var high = _values.length - 1;
    var mid = 0;
    var midStart = 0;

    while (low <= high) {
      mid = low + (high - low) ~/ 2;
      final midStop = _prefixSum[mid];
      midStart = midStop - _values[mid];

      if (sum < midStart) {
        high = mid - 1;
      } else if (sum >= midStop) {
        low = mid + 1;
      } else {
        break;
      }
    }

    return (index: mid, remainder: sum - midStart);
  }
}

/// Like [PrefixSumComputer], but [getIndexOf] takes constant time.
///
/// It needs memory for each number up to the sum of all values, and so it is for
/// small values, such as the numbers of view lines that model lines have.
///
/// It changes the list it is given, which must be growable, and whose owner may
/// not use it any more.
class ConstantTimePrefixSumComputer(final List<int> _values) {
  /// The values before this index have their sums.
  int _validCount = 0;

  /// The sum of the values up to each index, with the value there.
  final List<int> _prefixSum = [];

  /// For each number below the sum of all values the index of the value that it
  /// ends in.
  final List<int> _indexBySum = [];

  /// The sum of all values.
  int get totalSum {
    _ensureValid();
    return _indexBySum.length;
  }

  /// Returns the sum of the first [count] values.
  int getPrefixSum(int count) {
    _ensureValid();
    return _sumBefore(count);
  }

  int _sumBefore(int index) => index == 0 ? 0 : _prefixSum[index - 1];

  /// Returns the place of [sum]:
  /// `getPrefixSum(result.index) + result.remainder == sum`.
  ///
  /// A [sum] that no value has, such as the sum of all or more, belongs to the
  /// last value.
  PrefixSumIndexOfResult getIndexOf(int sum) {
    _ensureValid();
    final index = 0 <= sum && sum < _indexBySum.length
        ? _indexBySum[sum]
        : math.max(0, _values.length - 1);
    return (index: index, remainder: sum - _sumBefore(index));
  }

  void removeValues(int start, int deleteCount) {
    _values.removeRange(start, math.min(start + deleteCount, _values.length));
    _invalidate(start);
  }

  void insertValues(int insertIndex, List<int> insertValues) {
    _values.insertAll(insertIndex, insertValues);
    _invalidate(insertIndex);
  }

  void setValue(int index, int value) {
    if (_values[index] == value) {
      // no change
      return;
    }
    _values[index] = value;
    _invalidate(index);
  }

  void _invalidate(int index) => _validCount = math.min(_validCount, index);

  void _ensureValid() {
    if (_validCount == _values.length && _prefixSum.length == _validCount) {
      return;
    }
    _prefixSum.length = _validCount;
    _indexBySum.length = _sumBefore(_validCount);
    for (var i = _validCount; i < _values.length; i++) {
      for (var j = _values[i]; j > 0; j--) {
        _indexBySum.add(i);
      }
      _prefixSum.add(_indexBySum.length);
    }
    _validCount = _values.length;
  }
}
