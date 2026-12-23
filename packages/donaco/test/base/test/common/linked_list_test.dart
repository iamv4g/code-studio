// Upstream: src/vs/base/test/common/linkedList.test.ts
import 'package:donaco/src/base/common/linked_list.dart';
import 'package:test/test.dart';

import 'utils.dart';

void _assertElements<E>(LinkedList<E> list, List<E> elements) {
  // check size
  expect(list.length, elements.length);
  expect(list.isEmpty, elements.isEmpty);

  // assert toArray
  expect(list.toList(), elements);

  // assert Symbol.iterator (1)
  expect([...list], elements);

  // assert Symbol.iterator (2)
  var index = 0;
  for (final item in list) {
    expect(item, elements[index++]);
  }
  expect(index, elements.length);
}

void main() {
  group('LinkedList', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('Push/Iter', () {
      final list = LinkedList<int>();
      list.push(0);
      list.push(1);
      list.push(2);
      _assertElements(list, [0, 1, 2]);
    });

    test('Push/Remove', () {
      var list = LinkedList<int>();
      var disp = list.push(0);
      list.push(1);
      list.push(2);
      disp();
      _assertElements(list, [1, 2]);

      list = LinkedList();
      list.push(0);
      disp = list.push(1);
      list.push(2);
      disp();
      _assertElements(list, [0, 2]);

      list = LinkedList();
      list.push(0);
      list.push(1);
      disp = list.push(2);
      disp();
      _assertElements(list, [0, 1]);

      list = LinkedList();
      list.push(0);
      list.push(1);
      disp = list.push(2);
      disp();
      disp();
      _assertElements(list, [0, 1]);
    });

    test('Push/toArray', () {
      final list = LinkedList<String>();
      list.push('foo');
      list.push('bar');
      list.push('far');
      list.push('boo');

      _assertElements(list, ['foo', 'bar', 'far', 'boo']);
    });

    test('unshift/Iter', () {
      final list = LinkedList<int>();
      list.unshift(0);
      list.unshift(1);
      list.unshift(2);
      _assertElements(list, [2, 1, 0]);
    });

    test('unshift/Remove', () {
      var list = LinkedList<int>();
      var disp = list.unshift(0);
      list.unshift(1);
      list.unshift(2);
      disp();
      _assertElements(list, [2, 1]);

      list = LinkedList();
      list.unshift(0);
      disp = list.unshift(1);
      list.unshift(2);
      disp();
      _assertElements(list, [2, 0]);

      list = LinkedList();
      list.unshift(0);
      list.unshift(1);
      disp = list.unshift(2);
      disp();
      _assertElements(list, [1, 0]);
    });

    test('unshift/toArray', () {
      final list = LinkedList<String>();
      list.unshift('foo');
      list.unshift('bar');
      list.unshift('far');
      list.unshift('boo');
      _assertElements(list, ['boo', 'far', 'bar', 'foo']);
    });

    test('pop/unshift', () {
      final list = LinkedList<String>();
      list.push('a');
      list.push('b');

      _assertElements(list, ['a', 'b']);

      final a = list.shift();
      expect(a, 'a');
      _assertElements(list, ['b']);

      list.unshift('a');
      _assertElements(list, ['a', 'b']);

      final b = list.pop();
      expect(b, 'b');
      _assertElements(list, ['a']);
    });
  });

  // The tests below are our own.

  test('an empty list has nothing to give', () {
    final list = LinkedList<int>()..push(1);
    expect(list.peek(), 1);
    list.clear();
    _assertElements(list, []);
    expect([list.shift(), list.pop(), list.peek()], [null, null, null]);
  });

  test('can change while something iterates over it', () {
    final list = LinkedList<int>();
    final remove = [for (var i = 0; i < 4; i++) list.push(i)];
    final seen = <int>[];
    for (final element in list) {
      seen.add(element);
      if (element == 1) {
        remove[1]();
        remove[2]();
        list.push(4);
      }
    }
    // The iteration stands at 1, which still leads to 2.
    expect(seen, [0, 1, 2, 3, 4]);
    _assertElements(list, [0, 3, 4]);
  });

  test('a late removal empties the list, as upstream does', () {
    final list = LinkedList<int>();
    final remove = list.push(0);
    list.clear();
    list.push(1);
    list.push(2);
    remove();
    expect(list.isEmpty, isTrue);
    expect(list.toList(), isEmpty);
    expect(list.length, 1);
  });

  test('a removal after pop or shift takes one more, as upstream does', () {
    final list = LinkedList<int>();
    final remove = [for (var i = 0; i < 6; i++) list.push(i)];
    list.pop();
    remove[5]();
    expect(list.toList(), [0, 1, 2, 3]);
    list.shift();
    remove[0]();
    expect(list.toList(), [2, 3]);
    expect(list.length, 2);
  });

  test('a removal after pop can leave a list without an end', () {
    final list = LinkedList<int>()..push(0);
    final removeB = list.push(1);
    list.pop();
    removeB();
    expect((list.isEmpty, list.peek()), (false, null));
    // As in upstream, a new element cannot be reached.
    final removeC = list.push(2);
    expect(list.toList(), [0]);
    removeC();
    expect(list.isEmpty, isTrue);
  });
}
