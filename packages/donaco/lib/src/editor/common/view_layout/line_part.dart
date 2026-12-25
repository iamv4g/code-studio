/// What is special about a part of a line. A set of flags.
extension type const LinePartMetadata(int value) {
  static const none = LinePartMetadata(0);
  static const whitespace = LinePartMetadata(1);
  static const pseudoBefore = LinePartMetadata(2);
  static const pseudoAfter = LinePartMetadata(4);

  LinePartMetadata operator |(LinePartMetadata other) =>
      LinePartMetadata(value | other.value);

  /// Whether this has at least one of the flags of [other].
  bool contains(LinePartMetadata other) => value & other.value != 0;
}

/// A part of a line that is drawn in one style.
class const LinePart(
  /// The offset after the last character of this part.
  final int endIndex,

  /// The names of its classes, with spaces between them.
  final String type,
  final LinePartMetadata metadata, {
  required final bool containsRtl,
}) {
  bool get isWhitespace => metadata.contains(.whitespace);

  bool get isPseudoAfter => metadata.contains(.pseudoAfter);
}
