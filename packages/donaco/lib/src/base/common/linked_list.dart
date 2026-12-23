class _Node<E>(final E element) {
  _Node<E>? next;
  _Node<E>? prev;
}

/// A list whose elements can be removed without looking for them.
///
/// Unlike with a [List], elements may be added and removed while something
/// iterates over it.
class LinkedList<E> extends Iterable<E> {
  _Node<E>? _first;
  _Node<E>? _last;
  int _size = 0;

  @override
  int get length => _size;

  @override
  bool get isEmpty => _first == null;

  void clear() {
    var node = _first;
    while (node != null) {
      final next = node.next;
      node.prev = null;
      node.next = null;
      node = next;
    }

    _first = null;
    _last = null;
    _size = 0;
  }

  /// Adds [element] at the start and returns the function that removes it.
  void Function() unshift(E element) => _insert(element, atTheEnd: false);

  /// Adds [element] at the end and returns the function that removes it.
  void Function() push(E element) => _insert(element, atTheEnd: true);

  void Function() _insert(E element, {required bool atTheEnd}) {
    final newNode = _Node(element);
    final oldFirst = _first;
    final oldLast = _last;
    if (oldFirst == null) {
      _first = newNode;
      _last = newNode;
    } else if (atTheEnd) {
      // push
      _last = newNode;
      newNode.prev = oldLast;
      // Without a last element although there is a first one, see [_remove],
      // the new one cannot be reached.
      oldLast?.next = newNode;
    } else {
      // unshift
      _first = newNode;
      newNode.next = oldFirst;
      oldFirst.prev = newNode;
    }
    _size += 1;

    var didRemove = false;
    return () {
      if (!didRemove) {
        didRemove = true;
        _remove(newNode);
      }
    };
  }

  /// Removes the first element and returns it, or null if there is none.
  E? shift() {
    final first = _first;
    if (first == null) {
      return null;
    }
    _remove(first);
    return first.element;
  }

  /// Removes the last element and returns it, or null if there is none.
  E? pop() {
    final last = _last;
    if (last == null) {
      return null;
    }
    _remove(last);
    return last.element;
  }

  /// Returns the last element, or null if there is none.
  E? peek() => _last?.element;

  /// As upstream does, this also comes here with a node that [clear], [shift]
  /// or [pop] removed before, when the function that [push] returned is called
  /// later. Then another element is lost: the first or the last one, or all if
  /// the node had no neighbors.
  void _remove(_Node<E> node) {
    switch ((node.prev, node.next)) {
      case (final prev?, final next?):
        // middle
        prev.next = next;
        next.prev = prev;
      case (null, null):
        // only node
        _first = null;
        _last = null;
      case (_, null):
        // last
        _last = _last?.prev;
        _last?.next = null;
      case (null, _):
        // first
        _first = _first?.next;
        _first?.prev = null;
    }

    // done
    _size -= 1;
  }

  @override
  Iterator<E> get iterator => _elements().iterator;

  Iterable<E> _elements() sync* {
    var node = _first;
    while (node != null) {
      yield node.element;
      node = node.next;
    }
  }
}
