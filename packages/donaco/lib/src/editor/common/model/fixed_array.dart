import 'dart:math' as math;

/// An array that avoids being sparse by always filling up unused indices with a
/// default value.
class FixedArray<T>(final T _default) {
  final List<T> _store = [];

  T operator [](int index) => index < _store.length ? _store[index] : _default;

  void operator []=(int index, T value) {
    while (index >= _store.length) {
      _store.add(_default);
    }
    _store[index] = value;
  }

  /// Puts [newLength] default values in the place of [oldLength] values.
  void replace(int index, int oldLength, int newLength) {
    if (index >= _store.length) {
      return;
    }
    _store.replaceRange(
      index,
      math.min(index + oldLength, _store.length),
      Iterable.generate(newLength, (_) => _default),
    );
  }

  void delete(int deleteIndex, int deleteCount) =>
      replace(deleteIndex, deleteCount, 0);

  void insert(int insertIndex, int insertCount) =>
      replace(insertIndex, 0, insertCount);
}
