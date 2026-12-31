import 'package:donaco/src/base/common/code_point_map.dart';
import 'package:test/test.dart';

void main() {
  test('asks once for each code point', () {
    final asked = <int>[];
    int ask(int codePoint) {
      asked.add(codePoint);
      return 1 + codePoint % 0xffff;
    }

    final map = CodePointMap(ask);
    const codePoints = [0, 1, 0x3ff, 0x400, 0x7ff, 0xffff, 0x10000, 0x10ffff];
    for (var i = 0; i < 2; i++) {
      for (final codePoint in codePoints) {
        expect(map[codePoint], 1 + codePoint % 0xffff);
      }
    }
    expect(asked, codePoints);
    expect(() => map[0x110000], throwsRangeError);
  });
}
