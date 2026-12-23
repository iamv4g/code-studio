import 'package:donaco/src/base/common/arrays.dart';
import 'package:test/test.dart';

import 'utils.dart';

// binarySearch2 is tested as in upstream's arrays.test.ts. Its other tests are
// about functions that are not ported yet.
void main() {
  group('Arrays', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('binarySearch2', () {
      const array = [1, 4, 5, 7, 55, 59, 60, 61, 64, 69];
      int Function(int index) compareTo(int key) =>
          (index) => array[index] - key;

      expect(binarySearch2(10, compareTo(1)), 0);
      expect(binarySearch2(10, compareTo(5)), 2);

      // insertion point
      expect(binarySearch2(10, compareTo(0)), -1);
      expect(binarySearch2(10, compareTo(6)), -4);
      expect(binarySearch2(10, compareTo(70)), -11);
      expect(binarySearch2(2, compareTo(5)), -3);
    });

    // Our own.
    test('binarySearch2 looks at the lower of two middle elements', () {
      expect(binarySearch2(2, (_) => 0), 0);
      expect(binarySearch2(4, (_) => 0), 1);
    });
  });

  // Our own: upstream has no tests for it.
  group('CallbackIterable', () {
    late List<int> visited;

    setUp(() => visited = []);

    CallbackIterable<int> iterableOf(List<int> items) =>
        CallbackIterable((callback) {
          for (final item in items) {
            visited.add(item);
            if (!callback(item)) {
              return;
            }
          }
        });

    test('empty has no items', () {
      const CallbackIterable<int> iterable = .empty();
      expect(iterable.toList(), isEmpty);
      expect(iterable.lastWhereOrNull((_) => true), isNull);
      expect(iterable.findLastMaxBy((a, b) => a - b), isNull);
    });

    test('where and map go through the items once, one after the other', () {
      final log = <String>[];
      final iterable = iterableOf([1, 2, 3, 4])
          .where((item) {
            log.add('where $item');
            return item.isEven;
          })
          .map((item) {
            log.add('map $item');
            return '$item!';
          });
      expect(visited, isEmpty);
      expect(iterable.toList(), ['2!', '4!']);
      expect(visited, [1, 2, 3, 4]);
      expect(log, [
        'where 1', 'where 2', 'map 2', 'where 3', 'where 4', 'map 4', //
      ]);
    });

    test('where and map stop when the callback returns false', () {
      final taken = <int>[];
      iterableOf([1, 2, 3, 4, 5])
          .where((item) => item > 1)
          .map((item) => item * 10)
          .iterate((item) {
            taken.add(item);
            return item < 30;
          });
      expect(taken, [20, 30]);
      expect(visited, [1, 2, 3]);
    });

    test('lastWhereOrNull', () {
      final iterable = iterableOf([1, 2, 3, 4, 5]);
      expect(iterable.lastWhereOrNull((item) => item.isEven), 4);
      expect(iterable.lastWhereOrNull((item) => item > 5), isNull);
    });

    test('findLastMaxBy takes the first of equal items', () {
      final items = [(1, 'a'), (3, 'b'), (3, 'c'), (2, 'd')];
      final iterable = CallbackIterable<(int, String)>(items.every);
      expect(iterable.findLastMaxBy((a, b) => a.$1 - b.$1), (3, 'b'));
    });

    test('findLastMaxBy can return null as an item', () {
      final iterable = CallbackIterable<int?>([null, -1].every);
      expect(iterable.findLastMaxBy((a, b) => (a ?? 0) - (b ?? 0)), isNull);
    });
  });
}
