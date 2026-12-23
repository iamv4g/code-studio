// Upstream has no test files for size.ts and dimension.ts.

import 'package:donaco/src/editor/common/core/2d/dimension.dart';
import 'package:donaco/src/editor/common/core/2d/size.dart';
import 'package:test/test.dart';

void main() {
  test('Size2D is a value', () {
    expect(const Size2D(1, 2), const Size2D(2, 1).transpose());
    expect(
      const Size2D(1, 2).hashCode,
      const Size2D(2, 1).transpose().hashCode,
    );
    expect(const Size2D(1, 2), isNot(const Size2D(1, 3)));
    expect(const Size2D(1, 2), isNot(const Size2D(3, 2)));
  });

  test('Dimension is a value', () {
    expect(const Size2D(1, 2.5).toDimension(), const Dimension(1, 2.5));
    expect(
      const Size2D(1, 2.5).toDimension().hashCode,
      const Dimension(1, 2.5).hashCode,
    );
    expect(const Dimension(1, 2), isNot(const Dimension(1, 3)));
    expect(const Dimension(1, 2), isNot(const Dimension(3, 2)));
  });

  test('toString writes whole numbers without a fraction', () {
    expect(const Size2D(1, 2.5).toString(), '(1,2.5)');
  });
}
