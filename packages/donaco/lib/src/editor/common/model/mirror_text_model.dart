import '../core/range.dart';

/// A change of the text, with the place it had before the change.
class const ModelContentChange({
  /// The old range that got replaced.
  required final Range range,

  /// The offset of the range that got replaced.
  required final int rangeOffset,

  /// The length of the range that got replaced.
  required final int rangeLength,

  /// The new text for the range.
  required final String text,
});
