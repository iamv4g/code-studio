// Upstream: src/vs/editor/test/common/viewModel/prefixSumComputer.test.ts
import 'dart:typed_data';

import 'package:donaco/src/editor/common/model/prefix_sum_computer.dart';
import 'package:test/test.dart';

/// What the tests need of both classes.
abstract interface class _IPrefixSumComputer {
  int get totalSum;

  /// Returns the sum of the first [count] values.
  int getPrefixSum(int count);
  PrefixSumIndexOfResult getIndexOf(int sum);
  void setValue(int index, int value);
  void insertValues(int insertIndex, List<int> insertValues);
  void removeValues(int start, int deleteCount);
}

class _ConstantTime(super.values)
    extends ConstantTimePrefixSumComputer
    implements _IPrefixSumComputer;

class _Lazy(List<int> values) implements _IPrefixSumComputer {
  final PrefixSumComputer _computer = PrefixSumComputer(.fromList(values));

  @override
  int get totalSum => _computer.totalSum;

  @override
  int getPrefixSum(int count) => _computer.getPrefixSum(count - 1);

  @override
  PrefixSumIndexOfResult getIndexOf(int sum) => _computer.getIndexOf(sum);

  @override
  void setValue(int index, int value) => _computer.setValue(index, value);

  @override
  void insertValues(int insertIndex, List<int> insertValues) =>
      _computer.insertValues(insertIndex, .fromList(insertValues));

  @override
  void removeValues(int start, int deleteCount) =>
      _computer.removeValues(start, deleteCount);
}

void _forBoth(List<int> values, void Function(_IPrefixSumComputer psc) body) {
  body(_Lazy(values));
  body(_ConstantTime([...values]));
}

void main() {
  group('Editor ViewModel - PrefixSumComputer', () {
    test('comprehensive setValue and getIndexOf', () {
      _forBoth([1, 1, 2, 1, 3], (psc) {
        expect(psc.totalSum, 8);
        expect(psc.getPrefixSum(0), 0);
        expect(psc.getPrefixSum(1), 1);
        expect(psc.getPrefixSum(2), 2);
        expect(psc.getPrefixSum(3), 4);
        expect(psc.getPrefixSum(4), 5);
        expect(psc.getPrefixSum(5), 8);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(1), (index: 1, remainder: 0));
        expect(psc.getIndexOf(2), (index: 2, remainder: 0));
        expect(psc.getIndexOf(3), (index: 2, remainder: 1));
        expect(psc.getIndexOf(4), (index: 3, remainder: 0));
        expect(psc.getIndexOf(5), (index: 4, remainder: 0));
        expect(psc.getIndexOf(6), (index: 4, remainder: 1));
        expect(psc.getIndexOf(7), (index: 4, remainder: 2));
        expect(psc.getIndexOf(8), (index: 4, remainder: 3));

        // [1, 2, 2, 1, 3]
        psc.setValue(1, 2);
        expect(psc.totalSum, 9);
        expect(psc.getPrefixSum(1), 1);
        expect(psc.getPrefixSum(2), 3);
        expect(psc.getPrefixSum(3), 5);
        expect(psc.getPrefixSum(4), 6);
        expect(psc.getPrefixSum(5), 9);

        // [1, 0, 2, 1, 3]
        psc.setValue(1, 0);
        expect(psc.totalSum, 7);
        expect(psc.getPrefixSum(1), 1);
        expect(psc.getPrefixSum(2), 1);
        expect(psc.getPrefixSum(3), 3);
        expect(psc.getPrefixSum(4), 4);
        expect(psc.getPrefixSum(5), 7);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(1), (index: 2, remainder: 0));
        expect(psc.getIndexOf(2), (index: 2, remainder: 1));
        expect(psc.getIndexOf(3), (index: 3, remainder: 0));
        expect(psc.getIndexOf(4), (index: 4, remainder: 0));
        expect(psc.getIndexOf(5), (index: 4, remainder: 1));
        expect(psc.getIndexOf(6), (index: 4, remainder: 2));

        // [1, 0, 0, 1, 3]
        psc.setValue(2, 0);
        expect(psc.totalSum, 5);
        expect(psc.getPrefixSum(1), 1);
        expect(psc.getPrefixSum(2), 1);
        expect(psc.getPrefixSum(3), 1);
        expect(psc.getPrefixSum(4), 2);
        expect(psc.getPrefixSum(5), 5);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(1), (index: 3, remainder: 0));
        expect(psc.getIndexOf(2), (index: 4, remainder: 0));
        expect(psc.getIndexOf(3), (index: 4, remainder: 1));
        expect(psc.getIndexOf(4), (index: 4, remainder: 2));

        // [1, 0, 0, 0, 3]
        psc.setValue(3, 0);
        expect(psc.totalSum, 4);
        expect(psc.getPrefixSum(1), 1);
        expect(psc.getPrefixSum(2), 1);
        expect(psc.getPrefixSum(3), 1);
        expect(psc.getPrefixSum(4), 1);
        expect(psc.getPrefixSum(5), 4);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(1), (index: 4, remainder: 0));
        expect(psc.getIndexOf(2), (index: 4, remainder: 1));
        expect(psc.getIndexOf(3), (index: 4, remainder: 2));

        // [1, 1, 0, 1, 1]
        psc.setValue(1, 1);
        psc.setValue(3, 1);
        psc.setValue(4, 1);
        expect(psc.totalSum, 4);
        expect(psc.getPrefixSum(1), 1);
        expect(psc.getPrefixSum(2), 2);
        expect(psc.getPrefixSum(3), 2);
        expect(psc.getPrefixSum(4), 3);
        expect(psc.getPrefixSum(5), 4);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(1), (index: 1, remainder: 0));
        expect(psc.getIndexOf(2), (index: 3, remainder: 0));
        expect(psc.getIndexOf(3), (index: 4, remainder: 0));
      });
    });

    // --- getTotalSum ---

    test('getTotalSum with typical values', () {
      _forBoth([1, 1, 2, 1, 3], (psc) => expect(psc.totalSum, 8));
      _forBoth([10], (psc) => expect(psc.totalSum, 10));
      _forBoth([5, 5, 5], (psc) => expect(psc.totalSum, 15));
    });

    test('getTotalSum with all zeroes', () {
      _forBoth([0, 0, 0], (psc) => expect(psc.totalSum, 0));
      _forBoth([0], (psc) => expect(psc.totalSum, 0));
    });

    test('getTotalSum with empty array', () {
      _forBoth([], (psc) => expect(psc.totalSum, 0));
    });

    test('getTotalSum with single element', () {
      _forBoth([0], (psc) => expect(psc.totalSum, 0));
      _forBoth([1], (psc) => expect(psc.totalSum, 1));
      _forBoth([100], (psc) => expect(psc.totalSum, 100));
    });

    // --- getPrefixSum ---

    test('getPrefixSum with typical values', () {
      _forBoth([1, 1, 2, 1, 3], (psc) {
        expect(psc.getPrefixSum(0), 0);
        expect(psc.getPrefixSum(1), 1);
        expect(psc.getPrefixSum(2), 2);
        expect(psc.getPrefixSum(3), 4);
        expect(psc.getPrefixSum(4), 5);
        expect(psc.getPrefixSum(5), 8);
      });
    });

    test('getPrefixSum with all zeroes', () {
      _forBoth([0, 0, 0], (psc) {
        expect(psc.getPrefixSum(0), 0);
        expect(psc.getPrefixSum(1), 0);
        expect(psc.getPrefixSum(2), 0);
        expect(psc.getPrefixSum(3), 0);
      });
    });

    test('getPrefixSum with single element', () {
      _forBoth([7], (psc) {
        expect(psc.getPrefixSum(0), 0);
        expect(psc.getPrefixSum(1), 7);
      });
    });

    test('getPrefixSum with empty array', () {
      _forBoth([], (psc) {
        expect(psc.getPrefixSum(0), 0);
      });
    });

    test('getPrefixSum with leading/trailing zeroes', () {
      _forBoth([0, 0, 3, 0, 0], (psc) {
        expect(psc.getPrefixSum(0), 0);
        expect(psc.getPrefixSum(1), 0);
        expect(psc.getPrefixSum(2), 0);
        expect(psc.getPrefixSum(3), 3);
        expect(psc.getPrefixSum(4), 3);
        expect(psc.getPrefixSum(5), 3);
      });
    });

    // --- getIndexOf ---

    test('getIndexOf with typical values', () {
      _forBoth([1, 1, 2, 1, 3], (psc) {
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(1), (index: 1, remainder: 0));
        expect(psc.getIndexOf(2), (index: 2, remainder: 0));
        expect(psc.getIndexOf(3), (index: 2, remainder: 1));
        expect(psc.getIndexOf(4), (index: 3, remainder: 0));
        expect(psc.getIndexOf(5), (index: 4, remainder: 0));
        expect(psc.getIndexOf(6), (index: 4, remainder: 1));
        expect(psc.getIndexOf(7), (index: 4, remainder: 2));
        expect(psc.getIndexOf(8), (index: 4, remainder: 3));
      });
    });

    test('getIndexOf with all zeroes', () {
      _forBoth([0, 0, 0], (psc) {
        expect(psc.getIndexOf(0), (index: 2, remainder: 0));
      });
    });

    test('getIndexOf with single zero', () {
      _forBoth([0], (psc) {
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
      });
    });

    test('getIndexOf with single element', () {
      _forBoth([5], (psc) {
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(1), (index: 0, remainder: 1));
        expect(psc.getIndexOf(4), (index: 0, remainder: 4));
      });
    });

    test('getIndexOf with leading zeroes', () {
      _forBoth([0, 0, 3], (psc) {
        expect(psc.getIndexOf(0), (index: 2, remainder: 0));
        expect(psc.getIndexOf(1), (index: 2, remainder: 1));
        expect(psc.getIndexOf(2), (index: 2, remainder: 2));
      });
    });

    test('getIndexOf with trailing zeroes', () {
      _forBoth([3, 0, 0], (psc) {
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(1), (index: 0, remainder: 1));
        expect(psc.getIndexOf(2), (index: 0, remainder: 2));
      });
    });

    test('getIndexOf with interleaved zeroes', () {
      _forBoth([0, 1, 0, 2, 0], (psc) {
        expect(psc.getIndexOf(0), (index: 1, remainder: 0));
        expect(psc.getIndexOf(1), (index: 3, remainder: 0));
        expect(psc.getIndexOf(2), (index: 3, remainder: 1));
      });
    });

    test('getIndexOf with all ones', () {
      _forBoth([1, 1, 1, 1, 1], (psc) {
        for (var i = 0; i < 5; i++) {
          expect(psc.getIndexOf(i), (index: i, remainder: 0));
        }
      });
    });

    test('getIndexOf with large value in single element', () {
      _forBoth([1000], (psc) {
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(500), (index: 0, remainder: 500));
        expect(psc.getIndexOf(999), (index: 0, remainder: 999));
      });
    });

    // --- setValue ---

    test('setValue no-op when value unchanged', () {
      _forBoth([1, 2, 3], (psc) {
        expect(psc.totalSum, 6);
        psc.setValue(1, 2);
        expect(psc.totalSum, 6);
      });
    });

    test('setValue increase', () {
      _forBoth([1, 2, 3], (psc) {
        psc.setValue(1, 5);
        expect(psc.totalSum, 9);
        expect(psc.getPrefixSum(2), 6);
        expect(psc.getPrefixSum(3), 9);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(1), (index: 1, remainder: 0));
        expect(psc.getIndexOf(5), (index: 1, remainder: 4));
        expect(psc.getIndexOf(6), (index: 2, remainder: 0));
      });
    });

    test('setValue decrease', () {
      _forBoth([1, 5, 3], (psc) {
        psc.setValue(1, 2);
        expect(psc.totalSum, 6);
        expect(psc.getIndexOf(1), (index: 1, remainder: 0));
        expect(psc.getIndexOf(2), (index: 1, remainder: 1));
        expect(psc.getIndexOf(3), (index: 2, remainder: 0));
      });
    });

    test('setValue to zero', () {
      _forBoth([1, 2, 3], (psc) {
        psc.setValue(1, 0);
        expect(psc.totalSum, 4);
        expect(psc.getPrefixSum(2), 1);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(1), (index: 2, remainder: 0));
      });
    });

    test('setValue from zero', () {
      _forBoth([0, 0, 0], (psc) {
        psc.setValue(1, 3);
        expect(psc.totalSum, 3);
        expect(psc.getIndexOf(0), (index: 1, remainder: 0));
        expect(psc.getIndexOf(2), (index: 1, remainder: 2));
      });
    });

    test('setValue on first element', () {
      _forBoth([1, 2, 3], (psc) {
        psc.setValue(0, 10);
        expect(psc.totalSum, 15);
        expect(psc.getPrefixSum(1), 10);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(9), (index: 0, remainder: 9));
        expect(psc.getIndexOf(10), (index: 1, remainder: 0));
      });
    });

    test('setValue on last element', () {
      _forBoth([1, 2, 3], (psc) {
        psc.setValue(2, 10);
        expect(psc.totalSum, 13);
        expect(psc.getIndexOf(3), (index: 2, remainder: 0));
        expect(psc.getIndexOf(12), (index: 2, remainder: 9));
      });
    });

    test('set all values to zero then restore', () {
      _forBoth([1, 2, 3], (psc) {
        psc.setValue(0, 0);
        psc.setValue(1, 0);
        psc.setValue(2, 0);
        expect(psc.totalSum, 0);
        expect(psc.getIndexOf(0), (index: 2, remainder: 0));

        psc.setValue(0, 4);
        expect(psc.totalSum, 4);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(3), (index: 0, remainder: 3));
      });
    });

    test('setValue multiple times on same index', () {
      _forBoth([1, 1, 1], (psc) {
        psc.setValue(1, 5);
        psc.setValue(1, 2);
        psc.setValue(1, 10);
        expect(psc.totalSum, 12);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(1), (index: 1, remainder: 0));
        expect(psc.getIndexOf(10), (index: 1, remainder: 9));
        expect(psc.getIndexOf(11), (index: 2, remainder: 0));
      });
    });

    // --- insertValues ---

    test('insertValues at beginning', () {
      _forBoth([3, 4], (psc) {
        psc.insertValues(0, [1, 2]);
        expect(psc.totalSum, 10);
        expect(psc.getPrefixSum(1), 1);
        expect(psc.getPrefixSum(2), 3);
        expect(psc.getPrefixSum(3), 6);
        expect(psc.getPrefixSum(4), 10);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(1), (index: 1, remainder: 0));
        expect(psc.getIndexOf(3), (index: 2, remainder: 0));
      });
    });

    test('insertValues at end', () {
      _forBoth([1, 2], (psc) {
        psc.insertValues(2, [3, 4]);
        expect(psc.totalSum, 10);
        expect(psc.getPrefixSum(3), 6);
        expect(psc.getPrefixSum(4), 10);
      });
    });

    test('insertValues in the middle', () {
      _forBoth([1, 4], (psc) {
        psc.insertValues(1, [2, 3]);
        expect(psc.totalSum, 10);
        expect(psc.getPrefixSum(1), 1);
        expect(psc.getPrefixSum(2), 3);
        expect(psc.getPrefixSum(3), 6);
        expect(psc.getPrefixSum(4), 10);
      });
    });

    test('insertValues with zeroes', () {
      _forBoth([1, 2], (psc) {
        psc.insertValues(1, [0, 0]);
        expect(psc.totalSum, 3);
        expect(psc.getPrefixSum(1), 1);
        expect(psc.getPrefixSum(2), 1);
        expect(psc.getPrefixSum(3), 1);
        expect(psc.getPrefixSum(4), 3);
      });
    });

    test('insertValues into all-zeroes', () {
      _forBoth([0, 0, 0], (psc) {
        psc.insertValues(1, [2, 3]);
        expect(psc.totalSum, 5);
        expect(psc.getPrefixSum(1), 0);
        expect(psc.getPrefixSum(2), 2);
        expect(psc.getPrefixSum(3), 5);
        expect(psc.getIndexOf(0), (index: 1, remainder: 0));
        expect(psc.getIndexOf(2), (index: 2, remainder: 0));
        expect(psc.getIndexOf(4), (index: 2, remainder: 2));
      });
    });

    test('insertValues into empty computer', () {
      _forBoth([], (psc) {
        psc.insertValues(0, [5, 3]);
        expect(psc.totalSum, 8);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(4), (index: 0, remainder: 4));
        expect(psc.getIndexOf(5), (index: 1, remainder: 0));
      });
    });

    // --- removeValues ---

    test('removeValues from beginning', () {
      _forBoth([1, 2, 3, 4], (psc) {
        psc.removeValues(0, 2);
        expect(psc.totalSum, 7);
        expect(psc.getPrefixSum(1), 3);
        expect(psc.getPrefixSum(2), 7);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(3), (index: 1, remainder: 0));
      });
    });

    test('removeValues from end', () {
      _forBoth([1, 2, 3, 4], (psc) {
        psc.removeValues(2, 2);
        expect(psc.totalSum, 3);
        expect(psc.getPrefixSum(1), 1);
        expect(psc.getPrefixSum(2), 3);
      });
    });

    test('removeValues from the middle', () {
      _forBoth([1, 2, 3, 4], (psc) {
        psc.removeValues(1, 2);
        expect(psc.totalSum, 5);
        expect(psc.getPrefixSum(1), 1);
        expect(psc.getPrefixSum(2), 5);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(1), (index: 1, remainder: 0));
        expect(psc.getIndexOf(4), (index: 1, remainder: 3));
      });
    });

    test('removeValues all', () {
      _forBoth([1, 2, 3], (psc) {
        psc.removeValues(0, 3);
        expect(psc.totalSum, 0);
      });
    });

    test('removeValues single element', () {
      _forBoth([5, 10, 15], (psc) {
        psc.removeValues(1, 1);
        expect(psc.totalSum, 20);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(5), (index: 1, remainder: 0));
        expect(psc.getIndexOf(19), (index: 1, remainder: 14));
      });
    });

    test('removeValues zero-valued elements', () {
      _forBoth([0, 0, 5, 0, 0], (psc) {
        psc.removeValues(0, 2);
        expect(psc.totalSum, 5);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(4), (index: 0, remainder: 4));
      });
    });

    // --- combined operations ---

    test('insert then remove', () {
      _forBoth([1, 2, 3], (psc) {
        psc.insertValues(1, [10, 20]);
        expect(psc.totalSum, 36);
        psc.removeValues(1, 2);
        expect(psc.totalSum, 6);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(1), (index: 1, remainder: 0));
        expect(psc.getIndexOf(3), (index: 2, remainder: 0));
      });
    });

    test('remove then insert at same position', () {
      _forBoth([1, 2, 3], (psc) {
        psc.removeValues(1, 1);
        psc.insertValues(1, [5]);
        expect(psc.totalSum, 9);
        expect(psc.getIndexOf(1), (index: 1, remainder: 0));
        expect(psc.getIndexOf(5), (index: 1, remainder: 4));
        expect(psc.getIndexOf(6), (index: 2, remainder: 0));
      });
    });

    test('setValue then insert then remove', () {
      _forBoth([1, 1, 1], (psc) {
        psc.setValue(0, 5);
        psc.insertValues(1, [10]);
        psc.removeValues(3, 1);
        // [5, 10, 1]
        expect(psc.totalSum, 16);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(4), (index: 0, remainder: 4));
        expect(psc.getIndexOf(5), (index: 1, remainder: 0));
        expect(psc.getIndexOf(14), (index: 1, remainder: 9));
        expect(psc.getIndexOf(15), (index: 2, remainder: 0));
      });
    });

    test('multiple queries between mutations are consistent', () {
      _forBoth([2, 3, 5], (psc) {
        expect(psc.totalSum, 10);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));

        psc.setValue(1, 0);
        expect(psc.totalSum, 7);
        expect(psc.getIndexOf(2), (index: 2, remainder: 0));

        psc.setValue(1, 3);
        expect(psc.totalSum, 10);
        expect(psc.getIndexOf(2), (index: 1, remainder: 0));
      });
    });

    // --- edge cases ---

    test('large values', () {
      _forBoth([100, 200, 300], (psc) {
        expect(psc.totalSum, 600);
        expect(psc.getPrefixSum(1), 100);
        expect(psc.getPrefixSum(2), 300);
        expect(psc.getPrefixSum(3), 600);
        expect(psc.getIndexOf(0), (index: 0, remainder: 0));
        expect(psc.getIndexOf(99), (index: 0, remainder: 99));
        expect(psc.getIndexOf(100), (index: 1, remainder: 0));
        expect(psc.getIndexOf(299), (index: 1, remainder: 199));
        expect(psc.getIndexOf(300), (index: 2, remainder: 0));
        expect(psc.getIndexOf(599), (index: 2, remainder: 299));
      });
    });

    test('many elements', () {
      _forBoth(List.filled(100, 1), (psc) {
        expect(psc.totalSum, 100);
        expect(psc.getPrefixSum(50), 50);

        for (var i = 0; i < 100; i++) {
          expect(psc.getIndexOf(i), (index: i, remainder: 0));
        }
      });
    });

    test('many elements all zeroes', () {
      _forBoth(List.filled(100, 0), (psc) {
        expect(psc.totalSum, 0);
        for (var i = 0; i <= 100; i++) {
          expect(psc.getPrefixSum(i), 0);
        }
        expect(psc.getIndexOf(0), (index: 99, remainder: 0));
      });
    });

    test('setValue between queries re-validates correctly', () {
      _forBoth([1, 1, 1, 1, 1], (psc) {
        expect(psc.totalSum, 5);

        psc.setValue(2, 10);
        expect(psc.totalSum, 14);
        expect(psc.getPrefixSum(3), 12);
        expect(psc.getIndexOf(2), (index: 2, remainder: 0));
        expect(psc.getIndexOf(11), (index: 2, remainder: 9));
        expect(psc.getIndexOf(12), (index: 3, remainder: 0));
        expect(psc.getIndexOf(13), (index: 4, remainder: 0));

        psc.setValue(0, 0);
        expect(psc.totalSum, 13);
        expect(psc.getIndexOf(0), (index: 1, remainder: 0));
      });
    });
  });
  group('PrefixSumComputer, not in upstream:', () {
    test('says whether something has changed', () {
      final computer = PrefixSumComputer(.fromList([1, 2, 3]));
      expect(computer.setValue(1, 2), isFalse);
      expect(computer.setValue(1, 5), isTrue);
      expect(computer.insertValues(1, Uint32List(0)), isFalse);
      expect(computer.insertValues(1, .fromList([4])), isTrue);
      expect(computer.count, 4);
      expect(computer.removeValues(4, 1), isFalse);
      expect(computer.removeValues(0, 0), isFalse);
      expect(computer.removeValues(1, -1), isFalse);
      expect(computer.removeValues(3, 9), isTrue);
      expect(computer.count, 3);
      expect(computer.totalSum, 10);
    });

    test('has unsigned numbers of 32 bits', () {
      final computer = PrefixSumComputer(.fromList([0xffffffff, 3]));
      expect(computer.totalSum, 2);
      expect(computer.setValue(0, -5), isTrue);
      expect(computer.setValue(0, -5), isFalse);
      expect(computer.totalSum, 3);
    });

    test(
      'finds the same index as upstream after a sum of more than 32 bits',
      () {
        // Two values have the sum 0 then, and the order of the search decides.
        final computer = PrefixSumComputer(.fromList([0xffffffff, 2, 5]));
        expect(computer.getIndexOf(0), (index: 1, remainder: 1));
      },
    );

    test('gives the sum of all values for an index after the last one', () {
      final computer = PrefixSumComputer(.fromList([1, 2]));
      expect(computer.getPrefixSum(9), 3);
      expect(computer.getPrefixSum(-1), 0);
      expect(computer.getIndexOf(-2), (index: 0, remainder: -2));
    });
  });

  group('ConstantTimePrefixSumComputer, not in upstream:', () {
    test('gives the last value for a sum that no value has', () {
      final computer = ConstantTimePrefixSumComputer([1, 2]);
      expect(computer.getIndexOf(-1), (index: 1, remainder: -2));
      expect(computer.getIndexOf(7), (index: 1, remainder: 6));
      computer.removeValues(1, 9);
      expect(computer.getIndexOf(1), (index: 0, remainder: 1));
    });
  });
}
