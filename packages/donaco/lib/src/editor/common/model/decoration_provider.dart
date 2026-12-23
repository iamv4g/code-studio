import '../core/range.dart';
import '../model.dart';

/// Gives decorations that are not stored in the text model, but computed.
///
/// Without a value a flag is false.
abstract interface class IDecorationProvider {
  /// Gets all the decorations in a range as a list. Only the lines of [range]
  /// are used for filtering.
  /// So for now it returns all the decorations on the same line as [range].
  ///
  /// With an [ownerId] other than 0 it ignores decorations belonging to other
  /// owners, and with [filterOutValidation] those specific to validation (i.e.
  /// warnings, errors).
  List<ModelDecoration> getDecorationsInRange(
    Range range, {
    required int ownerId,
    bool filterOutValidation,
    bool filterFontDecorations,
  });

  /// Gets all the decorations as a list. [getDecorationsInRange] explains the
  /// parameters.
  List<ModelDecoration> getAllDecorations({
    required int ownerId,
    bool filterOutValidation,
    bool filterFontDecorations,
    bool onlyMinimapDecorations,
  });
}

/// What tells the changes of the lines by decorations apart.
typedef LineChangingDecorationKey = ({
  int ownerId,
  String decorationId,
  int lineNumber,
});

/// A decoration that changed the height of a line.
class const LineHeightChangingDecoration({
  required final int ownerId,
  required final String decorationId,
  required final int lineNumber,

  /// A multiplier of the default height, or null if the decoration is gone.
  required final double? lineHeight,
}) {
  /// The same for every change of one line by one decoration.
  LineChangingDecorationKey get key =>
      (ownerId: ownerId, decorationId: decorationId, lineNumber: lineNumber);
}

/// A decoration that changed the font in a line.
class const LineFontChangingDecoration({
  required final int ownerId,
  required final String decorationId,
  required final int lineNumber,
}) {
  /// The same for every change of one line by one decoration.
  LineChangingDecorationKey get key =>
      (ownerId: ownerId, decorationId: decorationId, lineNumber: lineNumber);
}
