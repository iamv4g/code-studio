/// Searches a sorted collection of [length] elements that need not be a list.
///
/// [compareToKey] takes the index of an element and returns zero if it is equal
/// to the key, a negative number if it comes before the key, and a positive one
/// if it comes after it.
///
/// Returns the index of an element that is equal to the key. If there is none,
/// the result is `-(n + 1)`, where `n` is the index at which the key would have
/// to be inserted.
int binarySearch2(int length, int Function(int index) compareToKey) {
  var low = 0;
  var high = length - 1;

  while (low <= high) {
    final mid = (low + high) ~/ 2;
    final comp = compareToKey(mid);
    if (comp < 0) {
      low = mid + 1;
    } else if (comp > 0) {
      high = mid - 1;
    } else {
      return mid;
    }
  }
  return -(low + 1);
}

/// Items that are computed while a callback takes them, which is faster than an
/// iterator or a list.
///
/// [iterate] calls its callback for every item and stops when the callback
/// returns false.
class const CallbackIterable<T>(
  final void Function(bool Function(T item) callback) iterate,
) {
  const new empty() : this(_iterateNothing);

  static void _iterateNothing(bool Function(Never item) callback) {}

  List<T> toList() {
    final result = <T>[];
    iterate((item) {
      result.add(item);
      return true;
    });
    return result;
  }

  CallbackIterable<T> where(bool Function(T item) predicate) =>
      CallbackIterable(
        (callback) => iterate((item) => !predicate(item) || callback(item)),
      );

  CallbackIterable<R> map<R>(R Function(T item) mapFn) =>
      CallbackIterable((callback) => iterate((item) => callback(mapFn(item))));

  T? lastWhereOrNull(bool Function(T item) predicate) {
    T? result;
    iterate((item) {
      if (predicate(item)) {
        result = item;
      }
      return true;
    });
    return result;
  }

  /// Returns an item that is greater than or equal to all others.
  ///
  /// If there are several it is the first one, despite the name, which is
  /// upstream's.
  T? findLastMaxBy(Comparator<T> comparator) {
    T? result;
    var first = true;
    iterate((item) {
      if (first || comparator(item, result as T) > 0) {
        first = false;
        result = item;
      }
      return true;
    });
    return result;
  }
}
