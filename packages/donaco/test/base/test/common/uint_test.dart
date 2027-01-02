// Upstream has no test file for uint.ts.

import 'package:donaco/src/base/common/uint.dart';
import 'package:test/test.dart';

Future<void> main() async {
  test('toUint8 limits the value and cuts the fraction', () {
    expect(
      [
        for (final v in [-1, 0, 254.9, 255, 256]) toUint8(v),
      ],
      [0, 0, 254, 255, 255],
    );
  });

  test('toUint8 of NaN is 0, as `NaN | 0` is', () {
    expect(toUint8(double.nan), 0);
  });

  test('toUint32 is negative from 2^31 up to 2^32 - 1, as upstream is', () {
    expect(toUint32(-1), 0);
    expect(toUint32(0x7fffffff), 0x7fffffff);
    expect(toUint32(0x80000000), -0x80000000);
    expect(toUint32(0xffffffff), -1);
    expect(toUint32(0x100000000), 0xffffffff);
  });
}
