import 'position.dart';
import 'range.dart';

/// A single edit operation, that acts as a simple replace.
/// i.e. Replace text at `range` with `text` in model.
class const ISingleEditOperation({
  /// The range to replace. This can be empty to emulate a simple insert.
  required final Range range,

  /// The text to replace with. This can be null to emulate a simple delete.
  required final String? text,

  /// This indicates that this operation has "insert" semantics.
  /// i.e. forceMoveMarkers = true => if `range` is collapsed, all markers at
  /// the position will be moved.
  final bool? forceMoveMarkers,
});

abstract final class EditOperation {
  static ISingleEditOperation insert(Position position, String text) =>
      .new(range: .fromPositions(position), text: text, forceMoveMarkers: true);

  static ISingleEditOperation delete(Range range) =>
      .new(range: range, text: null);

  static ISingleEditOperation replace(Range range, String? text) =>
      .new(range: range, text: text);

  static ISingleEditOperation replaceMove(Range range, String? text) =>
      .new(range: range, text: text, forceMoveMarkers: true);
}
