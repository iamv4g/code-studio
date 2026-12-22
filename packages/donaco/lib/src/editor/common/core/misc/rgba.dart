/// A very VM friendly rgba datastructure.
class RGBA8 {
  RGBA8(int r, int g, int b, int a)
    : r = clamp(r),
      g = clamp(g),
      b = clamp(b),
      a = clamp(a);

  static final empty = RGBA8(0, 0, 0, 0);

  /// Red: integer in [0-255]
  final int r;

  /// Green: integer in [0-255]
  final int g;

  /// Blue: integer in [0-255]
  final int b;

  /// Alpha: integer in [0-255]
  final int a;

  bool equals(RGBA8 other) =>
      r == other.r && g == other.g && b == other.b && a == other.a;

  /// Limits [c] to 0-255.
  ///
  /// Upstream calls this `_clamp`, but uses it from other files.
  static int clamp(int c) {
    if (c < 0) {
      return 0;
    }
    if (c > 255) {
      return 255;
    }
    return c;
  }
}
