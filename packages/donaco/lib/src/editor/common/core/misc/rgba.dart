import 'package:meta/meta.dart';

/// A very VM friendly rgba datastructure.
@immutable
class Rgba8(int r, int g, int b, int a) {
  static final empty = Rgba8(0, 0, 0, 0);

  /// Red: integer in [0-255]
  final int r = clamp(r);

  /// Green: integer in [0-255]
  final int g = clamp(g);

  /// Blue: integer in [0-255]
  final int b = clamp(b);

  /// Alpha: integer in [0-255]
  final int a = clamp(a);

  @override
  bool operator ==(Object other) =>
      other is Rgba8 &&
      r == other.r &&
      g == other.g &&
      b == other.b &&
      a == other.a;

  @override
  int get hashCode => Object.hash(r, g, b, a);

  /// Limits [c] to 0-255.
  ///
  /// Upstream calls this `_clamp`, but uses it from other files.
  static int clamp(int c) => c.clamp(0, 255);
}
