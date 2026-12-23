// Upstream has no test file for rgba.ts.

import 'package:donaco/src/editor/common/core/misc/rgba.dart';
import 'package:test/test.dart';

void main() {
  test('components are limited to a byte', () {
    final color = Rgba8(-1, 0, 255, 256);
    expect([color.r, color.g, color.b, color.a], [0, 0, 255, 255]);
  });

  test('equality compares every component', () {
    final color = Rgba8(1, 2, 3, 4);
    expect(color, Rgba8(1, 2, 3, 4));
    expect(color.hashCode, Rgba8(1, 2, 3, 4).hashCode);
    expect(color, isNot(Rgba8(9, 2, 3, 4)));
    expect(color, isNot(Rgba8(1, 9, 3, 4)));
    expect(color, isNot(Rgba8(1, 2, 9, 4)));
    expect(color, isNot(Rgba8(1, 2, 3, 9)));
  });

  test('empty is transparent black', () {
    expect(Rgba8.empty, Rgba8(0, 0, 0, 0));
  });
}
