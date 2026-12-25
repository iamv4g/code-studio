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
