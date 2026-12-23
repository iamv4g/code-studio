import 'dart:math' as math;

/// `substring` as JavaScript has it.
extension ClampedSubstring on String {
  /// Returns the part between two offsets, in either order. What is outside of
  /// the text is cut.
  ///
  /// Only for offsets that may come from an older text. A tokenizer that is
  /// late gives such offsets, and the editor goes on until it has caught up.
  String clampedSubstring(int start, int end) {
    start = start.clamp(0, length);
    end = end.clamp(0, length);
    return substring(math.min(start, end), math.max(start, end));
  }
}
