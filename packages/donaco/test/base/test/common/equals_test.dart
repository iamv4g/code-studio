import 'package:donaco/src/base/common/equals.dart';
import 'package:meta/meta.dart';
import 'package:test/test.dart';

@immutable
class const _Value(final int id) {
  @override
  bool operator ==(Object other) => other is _Value && other.id == id;

  @override
  int get hashCode => id;
}

void main() {
  test('strictEquals compares numbers, strings and booleans by value', () {
    // Made at run time: equal constants are identical.
    final text = StringBuffer('ab')..write('c');
    for (final (a, b) in <(Object?, Object?)>[
      ('abc', '$text'),
      (1, 1),
      (1, 1.0),
      (1099511627776, int.parse('1099511627776')),
      (0.0, -0.0),
      (true, !false),
      (null, null),
    ]) {
      expect(strictEquals(a, b), isTrue, reason: '$a and $b');
      expect(strictEquals(b, a), isTrue, reason: '$b and $a');
    }
    for (final (a, b) in <(Object?, Object?)>[
      ('abc', 'abd'),
      ('1', 1),
      (1, 2),
      (0, false),
      (0, null),
      ('', null),
      (true, false),
      (double.nan, double.nan),
    ]) {
      expect(strictEquals(a, b), isFalse, reason: '$a and $b');
      expect(strictEquals(b, a), isFalse, reason: '$b and $a');
    }
  });

  test('strictEquals compares objects by identity', () {
    final a = _Value(int.parse('1'));
    final b = _Value(int.parse('1'));
    expect(a, b);
    // Taken from the object twice, a method is the same function.
    final list = <int>[];
    expect(strictEquals(list.clear, list.clear), isTrue);
    expect(strictEquals(list.clear, <int>[].clear), isFalse);
    expect(strictEquals(a, a), isTrue);
    expect(strictEquals(a, b), isFalse);
    expect(strictEquals([1], [1]), isFalse);
  });
}
