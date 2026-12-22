// Upstream has no test file for rgba.ts.

import 'package:donaco/src/editor/common/core/misc/rgba.dart';
import 'package:test/test.dart';

void main() {
  test('components are limited to a byte', () {
    final color = RGBA8(-1, 0, 255, 256);
    expect([color.r, color.g, color.b, color.a], [0, 0, 255, 255]);
  });

  test('equals compares every component', () {
    final color = RGBA8(1, 2, 3, 4);
    expect(color.equals(RGBA8(1, 2, 3, 4)), isTrue);
    expect(color.equals(RGBA8(9, 2, 3, 4)), isFalse);
    expect(color.equals(RGBA8(1, 9, 3, 4)), isFalse);
    expect(color.equals(RGBA8(1, 2, 9, 4)), isFalse);
    expect(color.equals(RGBA8(1, 2, 3, 9)), isFalse);
  });

  test('empty is transparent black', () {
    expect(RGBA8.empty.equals(RGBA8(0, 0, 0, 0)), isTrue);
  });
}
