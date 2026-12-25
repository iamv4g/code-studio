import 'dart:math';

import 'package:meta/meta.dart';

/// An immutable set of small numbers that are not negative, best below 32.
///
/// It uses one bit for each number. A [DenseKeyProvider] gives such numbers to
/// other values.
@immutable
class const SmallImmutableSet._(
  /// The bits of the numbers below 32.
  final int _items,

  /// The bits of the numbers from 32 on, 32 in each item. The last one is not
  /// 0.
  final List<int> _additionalItems,
) {
  static const empty = SmallImmutableSet._(0, []);

  /// Returns this set with [key], or itself if it has it and it is below 32.
  SmallImmutableSet add(int key) {
    final bit = 1 << (key & 31);
    if (key < 32) {
      final items = _items | bit;
      return items == _items
          ? this
          : SmallImmutableSet._(items, _additionalItems);
    }

    final index = (key >> 5) - 1;
    final additionalItems = [
      ..._additionalItems,
      for (var i = _additionalItems.length; i <= index; i++) 0,
    ];
    additionalItems[index] |= bit;
    return SmallImmutableSet._(_items, additionalItems);
  }

  bool has(int key) {
    final items = key < 32 ? _items : _additionalItem((key >> 5) - 1);
    return items & (1 << (key & 31)) != 0;
  }

  int _additionalItem(int index) =>
      index < _additionalItems.length ? _additionalItems[index] : 0;

  /// Returns the set of the numbers in this or in [other], and one of the two
  /// if it has them all and all of both are below 32. With an empty [other] it
  /// is always this one.
  SmallImmutableSet merge(SmallImmutableSet other) {
    // Nearly all nodes of a tree of brackets have the empty set.
    if (identical(other, empty)) {
      return this;
    }
    final items = _items | other._items;
    if (_additionalItems.isEmpty && other._additionalItems.isEmpty) {
      if (items == _items) {
        return this;
      }
      if (items == other._items) {
        return other;
      }
      return SmallImmutableSet._(items, const []);
    }

    final length = max(_additionalItems.length, other._additionalItems.length);
    return SmallImmutableSet._(items, [
      for (var i = 0; i < length; i++)
        _additionalItem(i) | other._additionalItem(i),
    ]);
  }

  bool intersects(SmallImmutableSet other) {
    if (_items & other._items != 0) {
      return true;
    }
    for (var i = 0; i < _additionalItems.length; i++) {
      if (_additionalItems[i] & other._additionalItem(i) != 0) {
        return true;
      }
    }
    return false;
  }

  @override
  bool operator ==(Object other) {
    if (other is! SmallImmutableSet ||
        _items != other._items ||
        _additionalItems.length != other._additionalItems.length) {
      return false;
    }
    for (var i = 0; i < _additionalItems.length; i++) {
      if (_additionalItems[i] != other._additionalItems[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(_items, Object.hashAll(_additionalItems));
}

/// Gives each value a key, counting from 0.
class DenseKeyProvider<T extends Object> {
  final _keys = <T, int>{};

  /// The values in the order of their keys.
  Iterable<T> get values => _keys.keys;

  int getKey(T value) => _keys.putIfAbsent(value, () => _keys.length);

  /// The value with this [key], or null if there is none.
  T? reverseLookup(int key) => values.elementAtOrNull(key);

  /// The values whose keys are in [set].
  List<T> reverseLookupSet(SmallImmutableSet set) => [
    for (final MapEntry(key: value, value: key) in _keys.entries)
      if (set.has(key)) value,
  ];
}
