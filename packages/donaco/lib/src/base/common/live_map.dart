import 'dart:typed_data';

class _Entry<K, V>(final K key, var V value) {
  _Entry<K, V>? previous;
  _Entry<K, V>? next;
  bool isRemoved = false;
}

/// A map that may change while something iterates over it, as a `Map` or `Set`
/// of JavaScript.
///
/// An iteration leaves out what was removed before its turn and reaches what
/// was added. A key that is removed and added again comes at the end, also when
/// it had its turn before. The maps of Dart throw instead.
class LiveMap<K, V>._(final Map<K, _Entry<K, V>> _index) {
  /// Compares keys with `==`.
  new() : this._({});

  /// Compares keys by identity.
  new identity() : this._(.identity());

  _Entry<K, V>? _first;
  _Entry<K, V>? _last;

  int get length => _index.length;

  bool containsKey(K key) => _index.containsKey(key);

  V? operator [](K key) => _index[key]?.value;

  void operator []=(K key, V value) {
    if (_index[key] case final entry?) {
      entry.value = value;
      return;
    }
    final entry = _index[key] = _Entry(key, value);
    entry.previous = _last;
    if (_last case final last?) {
      last.next = entry;
    } else {
      _first = entry;
    }
    _last = entry;
  }

  /// Removes [key] and returns its value, or null if there is none.
  V? remove(K key) {
    final entry = _index.remove(key);
    if (entry == null) {
      return null;
    }
    // The entry keeps its neighbor for iterations that are at it.
    entry.isRemoved = true;
    final _Entry(:previous, :next) = entry;
    if (previous == null) {
      _first = next;
    } else {
      previous.next = next;
    }
    if (next == null) {
      _last = previous;
    } else {
      next.previous = previous;
    }
    return entry.value;
  }

  void clear() {
    for (var entry = _first; entry != null; entry = entry.next) {
      entry.isRemoved = true;
      entry.previous = null;
    }
    _index.clear();
    _first = null;
    _last = null;
  }

  Iterable<K> get keys => _Entries(this, (entry) => entry.key);

  Iterable<V> get values => _Entries(this, (entry) => entry.value);

  Iterable<MapEntry<K, V>> get entries =>
      _Entries(this, (entry) => MapEntry(entry.key, entry.value));
}

/// What [_select] takes from each entry of a [LiveMap].
class _Entries<K, V, E>(
  final LiveMap<K, V> _map,
  final E Function(_Entry<K, V> entry) _select,
) extends Iterable<E> {
  @override
  Iterator<E> get iterator => _EntryIterator(_map, _select);
}

class _EntryIterator<K, V, E>(
  final LiveMap<K, V> _map,
  final E Function(_Entry<K, V> entry) _select,
) implements Iterator<E> {
  _Entry<K, V>? _entry;
  bool _isDone = false;
  E? _current;

  @override
  E get current => _current as E;

  @override
  bool moveNext() {
    if (_isDone) {
      return false;
    }
    // Go back to what is still there. It had its turn, and everything after it
    // did not.
    var entry = _entry;
    while (entry != null && entry.isRemoved) {
      entry = entry.previous;
    }
    final next = _entry = entry == null ? _map._first : entry.next;
    if (next == null) {
      _isDone = true;
      _current = null;
      return false;
    }
    // Not when it is asked for: the value may have changed by then.
    _current = _select(next);
    return true;
  }
}

/// The elements of a [LiveSet] in their order, with null in the place of those
/// that were removed.
///
/// When it is replaced by one without gaps it keeps its elements, so that an
/// iteration finds its place in the [next].
class _Slots<T extends Object> {
  final List<T?> elements = [];

  /// Changes when all elements are gone and the list starts anew.
  int clears = 0;
  _Slots<T>? next;
}

/// A set that may change while something iterates over it, with the order of a
/// `Set` of JavaScript, see [LiveMap].
///
/// It compares its elements by identity.
///
/// The observables spend much of their time here, and mostly ask for the
/// elements in the order in which they came. So a search first looks at the
/// place after the last one it found, at that place, and at the start. Only a
/// large set in which that fails gets an index.
class LiveSet<T extends Object> extends Iterable<T> {
  static const _maxLengthWithoutIndex = 8;

  _Slots<T> _slots = _Slots();
  int _length = 0;

  /// The place that the last search found, where the next one begins.
  int _last = 0;

  /// A hash table with the places of the first [_indexed] elements, each plus
  /// one, once it is needed. Zero is free. An entry whose element was removed
  /// stays, and leads to null.
  ///
  /// A map of identities in its place took more than half of the time that
  /// observing many observables needs.
  Uint32List? _index;
  int _indexed = 0;

  /// Where the index has room for the element that [_find] did not find.
  int? _free;

  @override
  int get length => _length;

  @override
  bool get isEmpty => _length == 0;

  @override
  bool get isNotEmpty => _length != 0;

  @override
  Iterator<T> get iterator => _LiveSetIterator(_slots);

  /// The element if there is exactly one, and otherwise null.
  T? get only {
    if (_length != 1) {
      return null;
    }
    final elements = _slots.elements;
    // Mostly there are no gaps.
    return elements[0] ?? first;
  }

  int? _indexOf(Object? element) {
    if (_length == 0) {
      return null;
    }
    final elements = _slots.elements;
    final last = _last;
    if (last + 1 < elements.length && identical(elements[last + 1], element)) {
      return _last = last + 1;
    }
    if (last < elements.length && identical(elements[last], element)) {
      return last;
    }
    if (identical(elements[0], element)) {
      return _last = 0;
    }
    if (_length > _maxLengthWithoutIndex) {
      return _find(element);
    }
    for (var i = 1; i < elements.length; i++) {
      if (identical(elements[i], element)) {
        return _last = i;
      }
    }
    return null;
  }

  /// Searches in the index, which it first completes.
  int? _find(Object? element) {
    final elements = _slots.elements;
    var index = _index;
    if (index == null || index.length < 2 * elements.length) {
      // The next power of two
      _index = index = .new(1 << (4 * elements.length).bitLength);
      _indexed = 0;
    }
    final mask = index.length - 1;
    for (; _indexed < elements.length; _indexed++) {
      if (elements[_indexed] case final element?) {
        var i = identityHashCode(element) & mask;
        while (index[i] != 0) {
          i = (i + 1) & mask;
        }
        index[i] = _indexed + 1;
      }
    }
    int? free;
    var i = identityHashCode(element) & mask;
    while (index[i] != 0) {
      final place = index[i] - 1;
      final found = elements[place];
      if (identical(found, element)) {
        return _last = place;
      }
      // Its entry is used again. Otherwise an element that comes and goes would
      // leave an ever longer row of them.
      if (found == null) {
        free ??= i;
      }
      i = (i + 1) & mask;
    }
    _free = free ?? i;
    return null;
  }

  @override
  bool contains(Object? element) =>
      element != null && _indexOf(element) != null;

  /// Returns whether [element] was not in the set.
  bool add(T element) {
    _free = null;
    if (_indexOf(element) != null) {
      return false;
    }
    final elements = _slots.elements..add(element);
    _length++;
    if (_free case final free?) {
      _index![free] = _indexed = elements.length;
    }
    return true;
  }

  /// Adds an [element] that is known not to be in the set, without a search.
  void addAbsent(T element) {
    assert(!contains(element));
    _slots.elements.add(element);
    _length++;
  }

  /// Returns whether [element] was in the set.
  bool remove(T element) {
    final i = _indexOf(element);
    if (i == null) {
      return false;
    }
    if (_length == 1) {
      clear();
      return true;
    }
    _slots.elements[i] = null;
    _length--;
    if (_slots.elements.length > 2 * _length + _maxLengthWithoutIndex) {
      _compact();
    }
    return true;
  }

  void clear() {
    if (_length != 0) {
      _slots
        ..elements.clear()
        ..clears += 1;
      _index = null;
      _length = 0;
    }
  }

  /// Takes the gaps out.
  void _compact() {
    final slots = _Slots<T>();
    slots.elements.addAll(_slots.elements.nonNulls);
    _slots.next = slots;
    _slots = slots;
    _index = null;
    _last = 0;
  }
}

class _LiveSetIterator<T extends Object>(var _Slots<T> _slots)
    implements Iterator<T> {
  int _clears = _slots.clears;
  int _next = 0;
  T? _current;

  @override
  T get current => _current!;

  @override
  bool moveNext() {
    if (_clears != _slots.clears || _slots.next != null) {
      _findPlace();
    }
    final elements = _slots.elements;
    while (_next < elements.length) {
      if (elements[_next++] case final element?) {
        _current = element;
        return true;
      }
    }
    _current = null;
    return false;
  }

  /// Goes to the place of this iteration after the set started anew or took its
  /// gaps out.
  void _findPlace() {
    while (true) {
      if (_clears != _slots.clears) {
        _clears = _slots.clears;
        _next = 0;
      }
      final next = _slots.next;
      if (next == null) {
        return;
      }
      // The elements before this one are at the same place without the gaps.
      var count = 0;
      for (var i = 0; i < _next; i++) {
        if (_slots.elements[i] != null) {
          count++;
        }
      }
      _slots = next;
      _clears = 0;
      _next = count;
    }
  }
}
