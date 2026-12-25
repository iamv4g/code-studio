import 'dart:math' as math;
import 'dart:typed_data';

import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/line_score.dart';
import 'package:test/test.dart';

void main() {
  test('the logarithm has the bits of FDLIBM', () {
    expect(naturalLogarithm(1), 0);
    // Of all numbers up to 20000, computed with e_log.c. `log` of dart:math has
    // other bits on some platforms.
    final bits = ByteData(8);
    var checksum = 0;
    for (var value = 1; value <= 20000; value++) {
      bits.setFloat64(0, naturalLogarithm(value));
      checksum = _add(checksum, bits.getUint32(0), bits.getUint32(4));
    }
    expect(checksum, 148435243);
    // Next to the place where the formula takes the next power of two.
    expect(naturalLogarithm(189812244), 19.06154595206996);
    expect(naturalLogarithm(1518497418), 21.140987142086434);
    // Next to the places where it takes the other formula, and leaves it.
    expect(naturalLogarithm(740881520), 20.42335127843848);
    expect(naturalLogarithm(762356985), 20.451925488198402);
  });

  test('the score of a line', () {
    expect(lineScore(0), 0.1);
    expect(lineScore(1), 1 + math.ln2);
  });

  test('the exact score has the bits of the package', () {
    expect(
      [
        for (final length in [0, 1, 2, 9, 80, 1000]) exactLineScore(length),
      ],
      [
        ...[42949672960, 727201176781, 901347114680],
        ...[1418449496666, 2316898269925, 3396784312923],
      ],
    );
    var checksum = 0;
    for (var length = 0; length <= 20000; length++) {
      final score = exactLineScore(length);
      checksum = _add(checksum, score ~/ 0x100000000, score % 0x100000000);
      expect(score / kExactScoreUnit, closeTo(lineScore(length), 1e-10));
    }
    expect(checksum, 1797579469);
  });
}

/// A checksum of [checksum] and two numbers of 32 bits.
int _add(int checksum, int high, int low) =>
    ((checksum * 31 + high) % 0x7fffffff * 31 + low) % 0x7fffffff;
