// Upstream has no test file for position.ts.

import 'package:donaco/src/editor/common/core/position.dart';
import 'package:test/test.dart';

void main() {
  test('delta stops at the first line and column', () {
    expect(const Position(3, 5).delta(1, -2).toString(), '(4,3)');
    expect(const Position(3, 5).delta(-9, -9).toString(), '(1,1)');
  });

  test('copyWith keeps the instance when nothing changes', () {
    const position = Position(3, 5);
    expect(position.copyWith(3), same(position));
    expect(position.copyWith(null, 1).toString(), '(3,1)');
  });

  test('order', () {
    const a = Position(1, 9);
    const b = Position(2, 1);
    expect(a.isBefore(b), isTrue);
    expect(b.isBefore(a), isFalse);
    expect(a.isBefore(a), isFalse);
    expect(a.isBeforeOrEqual(a), isTrue);
    expect(Position.compare(a, b), isNegative);
  });

  test('compare wraps to 32 bits, as upstream does', () {
    // Number.MAX_SAFE_INTEGER, which upstream uses as a column.
    const last = Position(1, 9007199254740991);
    expect(Position.compare(last, const Position(1, 5)), -6);
  });

  test('null equals only null', () {
    expect(Position.equalsOf(null, null), isTrue);
    expect(Position.equalsOf(null, const Position(1, 1)), isFalse);
    expect(Position.equalsOf(const Position(1, 1), null), isFalse);
  });
}
