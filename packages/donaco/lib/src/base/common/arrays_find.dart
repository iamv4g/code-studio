/// Finds the last item where predicate is true using binary search.
/// [predicate] must be monotonous, i.e. `array.map(predicate)` must be like
/// `[true, ..., true, false, ..., false]`!
///
/// Returns null if no item matches, otherwise the last item that matches the
/// predicate.
T? findLastMonotonous<T>(List<T> array, bool Function(T item) predicate) {
  final idx = findLastIdxMonotonous(array, predicate);
  return idx == -1 ? null : array[idx];
}

/// Finds the last item where predicate is true using binary search.
/// [predicate] must be monotonous, i.e. `array.map(predicate)` must be like
/// `[true, ..., true, false, ..., false]`!
///
/// Returns `startIdx - 1` if predicate is false for all items, otherwise the
/// index of the last item that matches the predicate.
int findLastIdxMonotonous<T>(
  List<T> array,
  bool Function(T item) predicate, {
  int startIdx = 0,
  int? endIdxEx,
}) {
  var i = startIdx;
  var j = endIdxEx ?? array.length;
  while (i < j) {
    final k = (i + j) ~/ 2;
    if (predicate(array[k])) {
      i = k + 1;
    } else {
      j = k;
    }
  }
  return i - 1;
}

/// Finds the first item where predicate is true using binary search.
/// [predicate] must be monotonous, i.e. `array.map(predicate)` must be like
/// `[false, ..., false, true, ..., true]`!
///
/// Returns null if no item matches, otherwise the first item that matches the
/// predicate.
T? findFirstMonotonous<T>(List<T> array, bool Function(T item) predicate) {
  final idx = findFirstIdxMonotonousOrArrLen(array, predicate);
  return idx == array.length ? null : array[idx];
}

/// Finds the first item where predicate is true using binary search.
/// [predicate] must be monotonous, i.e. `array.map(predicate)` must be like
/// `[false, ..., false, true, ..., true]`!
///
/// Returns [endIdxEx] if predicate is false for all items, otherwise the index
/// of the first item that matches the predicate.
int findFirstIdxMonotonousOrArrLen<T>(
  List<T> array,
  bool Function(T item) predicate, {
  int startIdx = 0,
  int? endIdxEx,
}) {
  var i = startIdx;
  var j = endIdxEx ?? array.length;
  while (i < j) {
    final k = (i + j) ~/ 2;
    if (predicate(array[k])) {
      j = k;
    } else {
      i = k + 1;
    }
  }
  return i;
}

/// Use this when
/// * You have a sorted array
/// * You query this array with a monotonous predicate to find the last item
///   that has a certain property.
/// * You query this array multiple times with monotonous predicates that get
///   weaker and weaker.
class MonotonousArray<T>(final List<T> _array) {
  static bool assertInvariants = false;

  int _findLastMonotonousLastIdx = 0;
  bool Function(T item)? _prevFindLastPredicate;

  /// The predicate must be monotonous, i.e. `array.map(predicate)` must be
  /// like `[true, ..., true, false, ..., false]`!
  /// For subsequent calls, current predicate must be weaker than (or equal to)
  /// the previous predicate, i.e. more entries must be `true`.
  T? findLastMonotonous(bool Function(T item) predicate) {
    if (assertInvariants) {
      if (_prevFindLastPredicate case final previous?) {
        for (final item in _array) {
          if (previous(item) && !predicate(item)) {
            throw StateError(
              'MonotonousArray: current predicate must be weaker than (or '
              'equal to) the previous predicate.',
            );
          }
        }
      }
      _prevFindLastPredicate = predicate;
    }

    final idx = findLastIdxMonotonous(
      _array,
      predicate,
      startIdx: _findLastMonotonousLastIdx,
    );
    _findLastMonotonousLastIdx = idx + 1;
    return idx == -1 ? null : _array[idx];
  }
}

/// Returns the first item that is equal to or greater than every other item.
T? findFirstMax<T>(List<T> array, Comparator<T> comparator) {
  if (array.isEmpty) {
    return null;
  }

  var max = array[0];
  for (var i = 1; i < array.length; i++) {
    final item = array[i];
    if (comparator(item, max) > 0) {
      max = item;
    }
  }
  return max;
}

/// Returns the last item that is equal to or greater than every other item.
T? findLastMax<T>(List<T> array, Comparator<T> comparator) {
  if (array.isEmpty) {
    return null;
  }

  var max = array[0];
  for (var i = 1; i < array.length; i++) {
    final item = array[i];
    if (comparator(item, max) >= 0) {
      max = item;
    }
  }
  return max;
}

/// Returns the first item that is equal to or less than every other item.
T? findFirstMin<T>(List<T> array, Comparator<T> comparator) =>
    findFirstMax(array, (a, b) => -comparator(a, b));

/// Returns the index of the first item that is equal to or greater than every
/// other item, or -1 if there is none.
int findMaxIdx<T>(List<T> array, Comparator<T> comparator) {
  if (array.isEmpty) {
    return -1;
  }

  var maxIdx = 0;
  for (var i = 1; i < array.length; i++) {
    final item = array[i];
    if (comparator(item, array[maxIdx]) > 0) {
      maxIdx = i;
    }
  }
  return maxIdx;
}
