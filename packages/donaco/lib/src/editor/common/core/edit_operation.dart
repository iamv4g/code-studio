import 'position.dart';
import 'range.dart';

/// A single edit operation, that acts as a simple replace.
/// i.e. Replace text at `range` with `text` in model.
class ISingleEditOperation {
  const ISingleEditOperation({
    required this.range,
    required this.text,
    this.forceMoveMarkers,
  });

  /// The range to replace. This can be empty to emulate a simple insert.
  final IRange range;

  /// The text to replace with. This can be null to emulate a simple delete.
  final String? text;

  /// This indicates that this operation has "insert" semantics.
  /// i.e. forceMoveMarkers = true => if `range` is collapsed, all markers at
  /// the position will be moved.
  final bool? forceMoveMarkers;
}

abstract final class EditOperation {
  static ISingleEditOperation insert(Position position, String text) =>
      ISingleEditOperation(
        range: Range(
          position.lineNumber,
          position.column,
          position.lineNumber,
          position.column,
        ),
        text: text,
        forceMoveMarkers: true,
      );

  static ISingleEditOperation delete(Range range) =>
      ISingleEditOperation(range: range, text: null);

  static ISingleEditOperation replace(Range range, String? text) =>
      ISingleEditOperation(range: range, text: text);

  static ISingleEditOperation replaceMove(Range range, String? text) =>
      ISingleEditOperation(range: range, text: text, forceMoveMarkers: true);
}
