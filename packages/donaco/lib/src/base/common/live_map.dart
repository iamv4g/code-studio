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

  Iterable<K> get keys => _entries.map((entry) => entry.key);

  Iterable<V> get values => _entries.map((entry) => entry.value);

  Iterable<MapEntry<K, V>> get entries =>
      _entries.map((entry) => MapEntry(entry.key, entry.value));

  Iterable<_Entry<K, V>> get _entries sync* {
    _Entry<K, V>? entry;
    while (true) {
      // Go back to what is still there. It had its turn, and everything after
      // it did not.
      while (entry != null && entry.isRemoved) {
        entry = entry.previous;
      }
      entry = entry == null ? _first : entry.next;
      if (entry == null) {
        return;
      }
      yield entry;
    }
  }
}
