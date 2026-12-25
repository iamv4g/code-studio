import '../core/misc/eol_counter.dart';
import '../core/range.dart';

/// A change of the text, with the place it had before the change.
class ModelContentChange({
  /// The old range that got replaced.
  required final Range range,

  /// The offset of the range that got replaced.
  required final int rangeOffset,

  /// The length of the range that got replaced.
  required final int rangeLength,

  /// The new text for the range.
  required final String text,

  /// The [countEol] of [text], if it is known already.
  final EolCount? _lines,
}) {
  /// The line endings of [text], counted once for all that need them.
  late final EolCount lines = _lines ?? countEol(text);
}
