// Upstream has no test file for point.ts.

import 'package:donaco/src/editor/common/core/2d/point.dart';
import 'package:test/test.dart';

void main() {
  test('is a value', () {
    expect(const Point(1, 2.5), const Point(2, 5).scale(0.5));
    expect(const Point(1, 2.5).hashCode, const Point(2, 5).scale(0.5).hashCode);
    expect(const Point(1, 2), isNot(const Point(1, 3)));
    expect(const Point(1, 2), isNot(const Point(3, 2)));
    expect(const Point(0, 0), const Point(-0.0, 0));
    expect(const Point(0, 0).hashCode, const Point(-0.0, 0).hashCode);
  });

  test('toString writes whole numbers without a fraction', () {
    expect(const Point(1, -2.5).toString(), '(1,-2.5)');
  });

  test('withThreshold', () {
    expect(const Point(5, -5).withThreshold(3), const Point(2, -2));
    expect(const Point(3, -3).withThreshold(3), const Point(0, 0));
    expect(const Point(1, -2).withThreshold(3).isZero, true);
  });
}
