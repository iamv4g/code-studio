import 'dart:math';

import 'package:donaco/src/base/common/live_map.dart';
import 'package:test/test.dart';

void main() {
  LiveMap<String, int> create(String keys) {
    final map = LiveMap<String, int>();
    for (final (index, key) in keys.split('').indexed) {
      map[key] = index;
    }
    return map;
  }

  /// The keys in the order of an iteration that calls [change] once, at [at].
  String visit(LiveMap<String, int> map, String at, void Function() change) {
    final visited = StringBuffer();
    var isChanged = false;
    for (final key in map.keys) {
      visited.write(key);
      if (key == at && !isChanged) {
        isChanged = true;
        change();
      }
    }
    return '$visited';
  }

  test('keeps the order in which the keys came', () {
    final map = create('abc');
    map['a'] = 5;
    expect(map.keys, ['a', 'b', 'c']);
    expect(map.values, [5, 1, 2]);
    expect(
      [for (final MapEntry(:key, :value) in map.entries) '$key$value'],
      ['a5', 'b1', 'c2'],
    );
    expect([map.length, map['a'], map['d']], [3, 5, null]);
    expect([map.containsKey('c'), map.containsKey('d')], [true, false]);
  });

  test('removes at the start, in the middle and at the end', () {
    for (final (key, rest) in [('a', 'bcd'), ('b', 'acd'), ('c', 'abd')]) {
      final map = create('abc');
      expect(map.remove(key), 'abc'.indexOf(key));
      expect(map.remove(key), isNull);
      map['d'] = 3;
      expect(map.keys.join(), rest);
      expect(map.length, 3);
    }
  });

  test('can be used after clear', () {
    final map = create('abc')..clear();
    expect(map.keys, isEmpty);
    expect(map.length, 0);
    map['d'] = 1;
    expect(map.keys, ['d']);
  });

  test('an iteration follows the changes', () {
    var map = create('abc');
    expect(visit(map, 'a', () => map.remove('b')), 'ac');
    map = create('abc');
    expect(visit(map, 'b', () => map['d'] = 3), 'abcd');
    map = create('abc');
    // Added again, in the first case after its turn and in the second before.
    expect(
      visit(map, 'b', () {
        map.remove('a');
        map['d'] = 3;
        map['a'] = 4;
      }),
      'abcda',
    );
    map = create('abc');
    expect(
      visit(map, 'a', () {
        map.remove('b');
        map['b'] = 3;
      }),
      'acb',
    );
    // The current one and all before it are gone.
    map = create('abcd');
    expect(
      visit(map, 'c', () {
        map.remove('b');
        map.remove('c');
        map.remove('a');
      }),
      'abcd',
    );
    map = create('abc');
    expect(
      visit(map, 'b', () {
        map.clear();
        map['d'] = 1;
      }),
      'abd',
    );
  });

  test('an iteration that has ended stays at the end', () {
    final map = LiveMap<String, int>()..['a'] = 1;
    final iterator = map.keys.iterator;
    expect([iterator.moveNext(), iterator.moveNext()], [true, false]);
    map['b'] = 2;
    expect(iterator.moveNext(), isFalse);
  });

  test('an iteration keeps the value that it came to', () {
    final map = LiveMap<String, int>()..['a'] = 1;
    final values = map.values.where((_) {
      map['a'] = 2;
      return true;
    });
    expect(values.toList(), [1]);
    final entries = map.entries.iterator..moveNext();
    expect(entries.current, same(entries.current));
  });

  test('identity tells equal keys apart', () {
    final [a, b] = [_AlwaysEqual(), _AlwaysEqual()];
    final map = LiveMap<_AlwaysEqual, int>.identity();
    map[a] = 1;
    map[b] = 2;
    expect([map[a], map[b]], [1, 2]);
  });

  group('LiveSet', () {
    test('only is the element of a set that has one', () {
      final set = LiveSet<String>();
      expect(set.only, isNull);
      set.add('a');
      expect(set.only, 'a');
      set.add('b');
      expect(set.only, isNull);
      set.remove('a');
      expect(set.only, 'b');
    });

    test('keeps each element once, in the order in which they came', () {
      final set = LiveSet<String>();
      expect([set.isEmpty, set.isNotEmpty], [true, false]);
      expect([set.add('a'), set.add('b'), set.add('a')], [true, true, false]);
      expect(set, ['a', 'b']);
      expect([set.length, set.isEmpty, set.isNotEmpty], [2, false, true]);
      expect([set.contains('a'), set.contains('c')], [true, false]);
      expect([set.remove('a'), set.remove('a')], [true, false]);
      expect(set, ['b']);
      set.clear();
      expect([set.isEmpty, set.contains('b')], [true, false]);
    });

    test('compares by identity', () {
      final set = LiveSet<List<int>>();
      final a = [1];
      expect(
        [
          set.add(a),
          set.add([1]),
        ],
        [true, true],
      );
      expect(
        [
          set.contains(a),
          set.contains([1]),
        ],
        [true, false],
      );
      const Object other = 'a';
      expect(set.contains(other), isFalse);
    });

    test('finds the elements of a large set in any order', () {
      final elements = [for (var i = 0; i < 1000; i++) Object()];
      final set = LiveSet<Object>();
      for (final (i, element) in elements.indexed) {
        expect(set.add(element), isTrue);
        // Neither the last, nor the next, nor the first place
        expect(set.contains(elements[i ~/ 2]), isTrue);
        expect(set.add(elements[i ~/ 3]), isFalse);
      }
      expect(set, elements);

      // Removed and added again, an element is at the end and is there once.
      for (var i = 999; i >= 0; i -= 3) {
        expect(set.remove(elements[i]), isTrue);
        expect(set.contains(elements[i]), isFalse);
        expect(set.add(elements[i]), isTrue);
        expect(set.contains(elements[i]), isTrue);
      }
      expect(set, [
        for (final (i, element) in elements.indexed)
          if (i % 3 != 0) element,
        for (var i = 999; i >= 0; i -= 3) elements[i],
      ]);

      // Backwards, until few are left.
      for (var i = 999; i > 4; i--) {
        expect(set.remove(elements[i]), isTrue);
        expect(set.contains(elements[i ~/ 2]), i ~/ 2 < i);
      }
      expect(set, [
        for (final i in [1, 2, 4, 3, 0]) elements[i],
      ]);
    });

    test('is as fast for a large set as for a small one', () {
      final elements = [for (var i = 0; i < 100000; i++) Object()];
      final set = LiveSet<Object>();
      elements.forEach(set.add);
      final other = Object();
      final watch = Stopwatch()..start();
      // Takes a fraction of a second. If it depended on the number of elements,
      // both together would take more than ten.
      for (var i = 0; i < 99999; i++) {
        set.add(other);
        set.remove(other);
      }
      expect(elements.reversed.every(set.contains), isTrue);
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
      expect(set.length, 100000);
      expect(set.contains(other), isFalse);
    });

    test('does the same as a Set of JavaScript', () {
      final random = Random(1);
      for (var run = 0; run < 300; run++) {
        final count = 1 + random.nextInt(60);
        final elements = [for (var i = 0; i < count; i++) Object()];
        final set = LiveSet<Object>();
        // All that was ever added, with null for what was removed. An iteration
        // of JavaScript goes along this list.
        final model = <Object?>[];
        final iterations = <({Iterator<Object> actual, List<int> next})>[];
        for (var step = 0; step < 150; step++) {
          final element = elements[random.nextInt(elements.length)];
          final isThere = model.contains(element);
          switch (random.nextInt(12)) {
            case 0 || 1 || 2:
              expect(set.add(element), !isThere);
              if (!isThere) {
                model.add(element);
              }
            case 3 when !isThere:
              set.addAbsent(element);
              model.add(element);
            case 4 || 5 || 6:
              expect(set.remove(element), isThere);
              if (isThere) {
                model[model.indexOf(element)] = null;
              }
            case 7:
              expect(set.contains(element), isThere);
            case 8:
              iterations.add((actual: set.iterator, next: [0]));
            case 9 when random.nextInt(8) == 0:
              set.clear();
              model.fillRange(0, model.length, null);
            case _ when iterations.isNotEmpty:
              final i = random.nextInt(iterations.length);
              final (:actual, :next) = iterations[i];
              while (next[0] < model.length && model[next[0]] == null) {
                next[0]++;
              }
              if (next[0] < model.length) {
                expect(actual.moveNext(), isTrue);
                expect(actual.current, same(model[next[0]++]));
              } else {
                expect(actual.moveNext(), isFalse);
                iterations.removeAt(i);
              }
          }
          expect(set, model.nonNulls);
          expect(set.length, model.nonNulls.length);
        }
      }
    });

    test('an iteration follows the changes', () {
      List<int> visit(void Function(LiveSet<int> set) change) {
        final set = LiveSet<int>();
        [1, 2, 3].forEach(set.add);
        final visited = <int>[];
        for (final element in set) {
          visited.add(element);
          if (visited.length == 1) {
            change(set);
          }
        }
        return visited;
      }

      expect(visit((set) => set.add(4)), [1, 2, 3, 4]);
      expect(visit((set) => set.remove(2)), [1, 3]);
      expect(visit((set) => set.remove(1)), [1, 2, 3]);
      expect(
        visit(
          (set) => set
            ..remove(1)
            ..add(1),
        ),
        [1, 2, 3, 1],
      );
      expect(visit((set) => set.clear()), [1]);
      expect(
        visit(
          (set) => set
            ..clear()
            ..add(5),
        ),
        [1, 5],
      );
    });
  });
}

class _AlwaysEqual {
  @override
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  bool operator ==(Object other) => other is _AlwaysEqual;

  @override
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  int get hashCode => 0;
}
