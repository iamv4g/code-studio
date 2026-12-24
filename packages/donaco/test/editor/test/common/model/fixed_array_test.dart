import 'dart:math';

import 'package:donaco/src/editor/common/model/fixed_array.dart';
import 'package:test/test.dart';

void main() {
  group('FixedArray, not in upstream:', () {
    late FixedArray<int> array;
    setUp(() {
      array = FixedArray(0);
      for (var i = 0; i < 4; i++) {
        array[i] = i + 1;
      }
    });

    List<int> firstOf(FixedArray<int> array) => [
      for (var i = 0; i < 8; i++) array[i],
    ];

    test('fills up unused indices', () {
      final array = FixedArray(0);
      expect(array[3], 0);
      array[3] = 7;
      expect(firstOf(array), [0, 0, 0, 7, 0, 0, 0, 0]);
      array[1] = 5;
      expect(firstOf(array), [0, 5, 0, 7, 0, 0, 0, 0]);
    });

    test('inserts default values', () {
      array.insert(1, 2);
      expect(firstOf(array), [1, 0, 0, 2, 3, 4, 0, 0]);
      array.insert(6, 1);
      array[6] = 9;
      expect(firstOf(array), [1, 0, 0, 2, 3, 4, 9, 0]);
    });

    test('deletes values', () {
      array.delete(1, 2);
      expect(firstOf(array), [1, 4, 0, 0, 0, 0, 0, 0]);
      array.delete(1, 9);
      expect(firstOf(array), [1, 0, 0, 0, 0, 0, 0, 0]);
      array.delete(5, 1);
      expect(firstOf(array), [1, 0, 0, 0, 0, 0, 0, 0]);
    });

    test('replaces values', () {
      array.replace(1, 2, 3);
      expect(firstOf(array), [1, 0, 0, 0, 4, 0, 0, 0]);
    });

    test('replaces no values and as many as before', () {
      array.replace(2, 0, 0);
      expect(firstOf(array), [1, 2, 3, 4, 0, 0, 0, 0]);
      array.replace(1, 2, 2);
      expect(firstOf(array), [1, 0, 0, 4, 0, 0, 0, 0]);
      array.replace(3, 2, 2);
      expect(firstOf(array), [1, 0, 0, 0, 0, 0, 0, 0]);
    });

    test('has a length', () {
      expect(FixedArray(0).length, 0);
      expect(array.length, 4);
      array.insert(1, 2);
      expect(array.length, 6);
      array.replace(4, 9, 1);
      expect(array.length, 5);
      array.insert(5, 3);
      expect(array.length, 5);
      array[7] = 1;
      expect(array.length, 8);
    });

    test('throws for a negative index', () {
      expect(() => array[-1], throwsRangeError);
      expect(() => array[-1] = 1, throwsRangeError);
    });

    test('lets go of the values that were deleted', () {
      expect(array.debugValues, unorderedEquals([0, 1, 2, 3, 4]));
      array.delete(1, 2);
      expect(array.debugValues, unorderedEquals([0, 1, 4, 0, 0]));
      for (var i = 0; i < 100; i++) {
        array
          ..replace(1, 1, 2)
          ..[1] = 5
          ..[2] = 6
          ..delete(1, 1);
      }
      // Their places are used again.
      expect(array.debugValues, hasLength(5));
    });

    test('is a plain list for whoever uses it', () {
      final random = Random(1);
      for (var round = 0; round < 200; round++) {
        final array = FixedArray(0);
        final list = <int>[];
        for (var step = 1; step < 60; step++) {
          final index = random.nextInt(list.length + 3);
          final oldLength = random.nextInt(random.nextBool() ? 3 : 12);
          final newLength = random.nextInt(random.nextBool() ? 3 : 20);
          if (random.nextBool()) {
            array[index] = step;
            while (list.length <= index) {
              list.add(0);
            }
            list[index] = step;
          } else {
            array.replace(index, oldLength, newLength);
            if (index < list.length) {
              list.replaceRange(
                index,
                min(index + oldLength, list.length),
                List.filled(newLength, 0),
              );
            }
          }
          expect(array.length, list.length);
          expect(
            [for (var i = 0; i < list.length + 2; i++) array[i]],
            [...list, 0, 0],
          );
        }
      }
    });
  });
}
