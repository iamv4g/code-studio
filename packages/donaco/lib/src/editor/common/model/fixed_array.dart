import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';

/// A list with a value for every index: a default one where nothing was set.
///
/// What it moves with a change are not the values but their numbers: to move a
/// reference costs the VM about ten times as much.
class FixedArray<T>(final T _default) {
  /// The values, in the order in which they came. The first is the default.
  late final List<T> _values = [_default];

  /// The values that the list refers to, which are not more than it needs.
  @visibleForTesting
  Iterable<T> get debugValues => _values;

  /// The indexes of [_values] that are free again.
  final List<int> _free = [];

  /// The index in [_values] of each value.
  final _numbers = FixedInt32Array();

  /// The index after the last value that was set.
  int get length => _numbers.length;

  T operator [](int index) => _values[_numbers[index]];

  void operator []=(int index, T value) {
    final number = _numbers[index];
    if (number != 0) {
      _values[number] = value;
    } else if (_free.isEmpty) {
      _numbers[index] = _values.length;
      _values.add(value);
    } else {
      _values[_numbers[index] = _free.removeLast()] = value;
    }
  }

  /// Puts [newLength] default values in the place of [oldLength] values.
  void replace(int index, int oldLength, int newLength) {
    final end = math.min(index + oldLength, length);
    for (var i = index; i < end; i++) {
      final number = _numbers[i];
      if (number != 0) {
        _values[number] = _default;
        _free.add(number);
      }
    }
    _numbers.replace(index, oldLength, newLength);
  }

  void delete(int deleteIndex, int deleteCount) =>
      replace(deleteIndex, deleteCount, 0);

  void insert(int insertIndex, int insertCount) =>
      replace(insertIndex, 0, insertCount);
}

/// A list with a number of 32 bits for every index: 0 where nothing was set.
///
/// The free room of the list is not at its end but where numbers were inserted
/// or deleted last, so that the next change near that place moves little.
class FixedInt32Array {
  /// The numbers before the gap, then the gap, which holds only 0, and then the
  /// numbers behind it.
  Int32List _numbers = Int32List(0);
  int _gapStart = 0;

  /// The index after the last number that was set.
  int get length => _length;
  int _length = 0;

  int get _gapLength => _numbers.length - _length;

  int operator [](int index) => index < _gapStart
      ? _numbers[index]
      : index < _length
      ? _numbers[index + _gapLength]
      : 0;

  void operator []=(int index, int number) {
    if (index >= _length) {
      _moveGapTo(_length);
      _reserve(index + 1 - _length);
      _length = _gapStart = index + 1;
    }
    _numbers[index < _gapStart ? index : index + _gapLength] = number;
  }

  /// Puts [newLength] times 0 in the place of [oldLength] numbers.
  void replace(int index, int oldLength, int newLength) {
    if (index >= _length) {
      return;
    }
    final end = math.min(index + oldLength, _length);
    if (index == end && newLength == 0) {
      return;
    }

    // Make the gap touch the old numbers, and let it swallow them.
    _moveGapTo(_gapStart.clamp(index, end));
    final gapEnd = _gapStart + _gapLength;
    _numbers
      ..fillRange(index, _gapStart, 0)
      ..fillRange(gapEnd, gapEnd + end - _gapStart, 0);
    _length -= end - index;
    _gapStart = index;

    _reserve(newLength);
    _length += newLength;
    _gapStart += newLength;
  }

  void _moveGapTo(int index) {
    final gapLength = _gapLength;
    final gapEnd = _gapStart + gapLength;
    if (index < _gapStart) {
      final moved = _gapStart - index;
      _numbers
        ..setRange(gapEnd - moved, gapEnd, _numbers, index)
        ..fillRange(index, math.min(_gapStart, index + gapLength), 0);
    } else if (index > _gapStart) {
      _numbers
        ..setRange(_gapStart, index, _numbers, gapEnd)
        ..fillRange(math.max(gapEnd, index), index + gapLength, 0);
    }
    _gapStart = index;
  }

  /// Makes the gap at least [count] long.
  void _reserve(int count) {
    if (_gapLength >= count) {
      return;
    }
    final needed = _length + count;
    final numbers = Int32List(needed + (needed >> 1) + 8);
    numbers
      ..setRange(0, _gapStart, _numbers)
      ..setRange(
        numbers.length - (_length - _gapStart),
        numbers.length,
        _numbers,
        _gapStart + _gapLength,
      );
    _numbers = numbers;
  }
}
