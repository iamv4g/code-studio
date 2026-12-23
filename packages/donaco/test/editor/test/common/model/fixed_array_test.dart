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
  });
}
