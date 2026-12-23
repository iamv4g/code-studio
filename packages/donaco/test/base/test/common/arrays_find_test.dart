// Upstream: src/vs/base/test/common/arraysFind.test.ts

import 'package:donaco/src/base/common/arrays_find.dart';
import 'package:test/test.dart';

void main() {
  group('Arrays', () {
    test('findLastMonotonous', () {
      const array = [1, 4, 5, 7, 55, 59, 60, 61, 64, 69];

      final result = findLastMonotonous(array, (n) => n <= 60);
      expect(result, 60);

      final result2 = findLastMonotonous(array, (n) => n <= 62);
      expect(result2, 61);

      final result3 = findLastMonotonous(array, (n) => n <= 1);
      expect(result3, 1);

      final result4 = findLastMonotonous(array, (n) => n <= 70);
      expect(result4, 69);

      final result5 = findLastMonotonous(array, (n) => n <= 0);
      expect(result5, null);
    });

    test('findFirstMonotonous', () {
      const array = [1, 4, 5, 7, 55, 59, 60, 61, 64, 69];

      final result = findFirstMonotonous(array, (n) => n >= 60);
      expect(result, 60);

      final result2 = findFirstMonotonous(array, (n) => n >= 62);
      expect(result2, 64);

      final result3 = findFirstMonotonous(array, (n) => n >= 1);
      expect(result3, 1);

      final result4 = findFirstMonotonous(array, (n) => n >= 70);
      expect(result4, null);

      final result5 = findFirstMonotonous(array, (n) => n >= 0);
      expect(result5, 1);
    });

    test('MonotonousArray', () {
      final arr = MonotonousArray([1, 4, 5, 7, 55, 59, 60, 61, 64, 69]);
      expect(arr.findLastMonotonous((n) => n <= 0), null);
      expect(arr.findLastMonotonous((n) => n <= 0), null);
      expect(arr.findLastMonotonous((n) => n <= 5), 5);
      expect(arr.findLastMonotonous((n) => n <= 6), 5);
      expect(arr.findLastMonotonous((n) => n <= 55), 55);
      expect(arr.findLastMonotonous((n) => n <= 60), 60);
      expect(arr.findLastMonotonous((n) => n <= 80), 69);
    });
  });

  // The next three are in upstream's arrays.test.ts.
  group('of arrays.test.ts', () {
    const array = [
      (v: 3, id: 'a'),
      (v: 5, id: 'b'),
      (v: 2, id: 'c'),
      (v: 2, id: 'd'),
      (v: 5, id: 'e'),
    ];

    int compare(({int v, String id}) a, ({int v, String id}) b) => a.v - b.v;

    test('findMaxBy', () {
      expect(findFirstMax(array, compare)!.id, 'b');
    });

    test('findLastMaxBy', () {
      expect(findLastMax(array, compare)!.id, 'e');
    });

    test('findMinBy', () {
      expect(findFirstMin(array, compare)!.id, 'c');
    });
  });

  test('an empty list has no first, last, smallest or largest item', () {
    const empty = <int>[];
    int compare(int a, int b) => a - b;
    expect(findLastMonotonous(empty, (_) => true), isNull);
    expect(findFirstMonotonous(empty, (_) => true), isNull);
    expect(findFirstMax(empty, compare), isNull);
    expect(findLastMax(empty, compare), isNull);
    expect(findFirstMin(empty, compare), isNull);
    expect(findMaxIdx(empty, compare), -1);
  });

  test('findMaxIdx returns the first of equal items', () {
    expect(findMaxIdx([1, 3, 2, 3], (a, b) => a - b), 1);
  });

  test('the index searches stay between startIdx and endIdxEx', () {
    const array = [1, 2, 3, 4, 5, 6];
    expect(
      findLastIdxMonotonous(array, (n) => n <= 9, startIdx: 1, endIdxEx: 4),
      3,
    );
    expect(
      findLastIdxMonotonous(array, (n) => n <= 0, startIdx: 2, endIdxEx: 4),
      1,
    );
    expect(
      findFirstIdxMonotonousOrArrLen(
        array,
        (n) => n >= 9,
        startIdx: 1,
        endIdxEx: 4,
      ),
      4,
    );
    expect(
      findFirstIdxMonotonousOrArrLen(
        array,
        (n) => n >= 0,
        startIdx: 2,
        endIdxEx: 4,
      ),
      2,
    );
  });

  test('MonotonousArray checks its predicates when asked to', () {
    addTearDown(() => MonotonousArray.assertInvariants = false);
    final unchecked = MonotonousArray([1, 2, 3])
      ..findLastMonotonous((n) => n <= 2);
    // A stronger predicate gives a wrong result.
    expect(unchecked.findLastMonotonous((n) => n <= 1), 2);

    MonotonousArray.assertInvariants = true;
    final checked = MonotonousArray([1, 2, 3])
      ..findLastMonotonous((n) => n <= 1)
      ..findLastMonotonous((n) => n <= 2);
    expect(
      () => checked.findLastMonotonous((n) => n <= 1),
      throwsA(isA<StateError>()),
    );
    expect(checked.findLastMonotonous((n) => n <= 3), 3);
  });
}
