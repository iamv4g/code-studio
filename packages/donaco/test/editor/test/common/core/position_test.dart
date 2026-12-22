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
    expect(position.copyWith(lineNumber: 3), same(position));
    expect(position.copyWith(column: 1).toString(), '(3,1)');
  });

  test('order', () {
    const a = Position(1, 9);
    const b = Position(2, 1);
    expect(a.isBefore(b), isTrue);
    expect(b.isBefore(a), isFalse);
    expect(a.isBefore(a), isFalse);
    expect(a.isBeforeOrEqual(a), isTrue);
    expect(a.compareTo(b), isNegative);
  });

  test('compare wraps to 32 bits, as upstream does', () {
    // Number.MAX_SAFE_INTEGER, which upstream uses as a column.
    const last = Position(1, 9007199254740991);
    expect(last.compareTo(const Position(1, 5)), -6);
  });

  test('equality looks at the line and the column', () {
    // Not constant, so that the two are different objects.
    final position = const Position(1, 1).delta(2, 4);
    expect(position, const Position(3, 5));
    expect(position.hashCode, const Position(3, 5).hashCode);
    expect(position, isNot(const Position(4, 5)));
    expect(position, isNot(const Position(3, 6)));
  });
}
