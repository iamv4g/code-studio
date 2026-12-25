import '../model.dart';
import 'position.dart';
import 'range.dart';

/// A single edit operation, that acts as a simple replace.
/// i.e. Replace text at [range] with [text] in model.
///
/// It takes the place of upstream's `ISingleEditOperation` and
/// `IIdentifiedSingleEditOperation`, and its named constructors that of
/// `EditOperation`.
class const SingleEditOperation({
  /// The range to replace. This can be empty to emulate a simple insert.
  required final Range range,

  /// The text to replace with. This can be null to emulate a simple delete.
  required final String? text,

  /// This indicates that this operation has "insert" semantics.
  /// i.e. forceMoveMarkers = true => if [range] is collapsed, all markers at
  /// the position will be moved.
  final bool? forceMoveMarkers,

  /// An identifier associated with this single edit operation.
  final SingleEditOperationIdentifier? identifier,

  /// This indicates that this operation is inserting automatic whitespace that
  /// can be removed on next model edit operation if
  /// [TextModelResolvedOptions.trimAutoWhitespace] is true.
  final bool isAutoWhitespaceEdit = false,

  /// This indicates that this operation is in a set of operations that are
  /// tracked and should not be "simplified".
  final bool isTracked = false,
}) {
  new insert(Position position, String text)
    : this(range: .fromPositions(position), text: text, forceMoveMarkers: true);

  const new delete(Range range) : this(range: range, text: null);

  const new replace(Range range, String? text) : this(range: range, text: text);

  const new replaceMove(Range range, String? text)
    : this(range: range, text: text, forceMoveMarkers: true);
}

extension TrackedEditOperation on SingleEditOperation {
  /// The same operation with [isTracked].
  SingleEditOperation asTracked() => .new(
    range: range,
    text: text,
    forceMoveMarkers: forceMoveMarkers,
    identifier: identifier,
    isAutoWhitespaceEdit: isAutoWhitespaceEdit,
    isTracked: true,
  );
}
