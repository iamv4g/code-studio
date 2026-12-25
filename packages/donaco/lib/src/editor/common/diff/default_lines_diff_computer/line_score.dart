/// The natural logarithm of [value], an integer from 1 to 2^31 - 1.
///
/// The scores of lines are sums of logarithms that are compared with each other,
/// so that the last bit can decide between two diffs. `log` of `dart:math` has
/// another last bit on some platforms. This one is the same on all of them, and
/// the same as `Math.log` of V8 on Intel; on ARM the compiler of V8 rounds some
/// products differently, for 14, 196 and 835 below 2000.
///
/// The formula is that of `e_log.c` of FDLIBM; see `NOTICE`.
double naturalLogarithm(int value) {
  // value = m * 2^k, with m from about 0.7 to 1.4.
  var k = value.bitLength - 1;
  final mantissa = value / (1 << k);
  var m = mantissa;
  if (m >= 1 + 0x6a09c / 0x100000) {
    m /= 2;
    k++;
  }

  final f = m - 1;
  final s = f / (2 + f);
  final z = s * s;
  final w = z * z;
  final r =
      z * (_kL1 + w * (_kL3 + w * (_kL5 + w * _kL7))) +
      w * (_kL2 + w * (_kL4 + w * _kL6));
  if (mantissa >= 1 + 0x6147a / 0x100000 && mantissa < 1 + 0x6b852 / 0x100000) {
    final half = 0.5 * f * f;
    return k * _kLn2High - ((half - (s * (half + r) + k * _kLn2Low)) - f);
  }
  return k * _kLn2High - ((s * (f - r) - k * _kLn2Low) - f);
}

// ln(2) in two parts, the first of them with zeros at its end.
const _kLn2High = 6.93147180369123816490e-01;
const _kLn2Low = 1.90821492927058770002e-10;

// The coefficients of the polynomial.
const _kL1 = 6.666666666666735130e-01;
const _kL2 = 3.999999999940941908e-01;
const _kL3 = 2.857142874366239149e-01;
const _kL4 = 2.222219843214978396e-01;
const _kL5 = 1.818357216161805012e-01;
const _kL6 = 1.531383769920937332e-01;
const _kL7 = 1.479819860511658591e-01;

/// The score of a line with [length] characters that is the same in both texts.
double lineScore(int length) =>
    length == 0 ? 0.1 : 1 + naturalLogarithm(1 + length);

/// What the score 1 is in the scores of [exactLineScore].
const kExactScoreUnit = 100 * 0x100000000;

/// [lineScore] as the package `@vscode/diff` has it, in units of
/// 1 / [kExactScoreUnit].
///
/// It is an integer, so that sums do not depend on their order. Two ways through
/// the same lines have the same score then.
int exactLineScore(int length) =>
    _exactScores[length] ??= _computeExactScore(length);

// The numbers of 128 bits take 10 microseconds on the web.
final _exactScores = <int, int>{0: kExactScoreUnit ~/ 10};

int _computeExactScore(int length) {
  // The logarithm to the base 2, bit by bit: the square of a number has twice
  // its logarithm. The number has 62 bits after the point, the result 40.
  final value = length + 1;
  var log2 = BigInt.from(value.bitLength - 1);
  var m = BigInt.from(value) << (63 - value.bitLength);
  for (var i = 0; i < 40; i++) {
    m = (m * m) >> 62;
    log2 <<= 1;
    if (m.bitLength > 63) {
      m >>= 1;
      log2 += BigInt.one;
    }
  }
  final ln = (log2 * _ln2) >> 64;
  return kExactScoreUnit + ((ln * BigInt.from(kExactScoreUnit)) >> 40).toInt();
}

/// ln(2), with 64 bits after the point.
final _ln2 = BigInt.parse('12786308645202655659');
