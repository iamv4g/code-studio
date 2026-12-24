import 'core/position.dart';
import 'core/selection.dart';

/// Describes the reason the cursor has changed its position.
enum CursorChangeReason {
  /// Unknown or not set.
  notSet,

  /// A `model.setValue()` was called.
  contentFlush,

  /// The `model` has been changed outside of this cursor and the cursor
  /// recovers its position from associated markers.
  recoverFromMarkers,

  /// There was an explicit user gesture.
  explicit,

  /// There was a Paste.
  paste,

  /// There was an Undo.
  undo,

  /// There was a Redo.
  redo,
}

/// An event describing that the cursor position has changed.
class const CursorPositionChangedEvent({
  /// Primary cursor's position.
  required final Position position,

  /// Secondary cursors' position.
  required final List<Position> secondaryPositions,
  required final CursorChangeReason reason,

  /// Source of the call that caused the event. Possible sources include
  /// `'mouse'`, `'keyboard'`, and `'api'`.
  required final String source,
});

/// An event describing that the cursor selection has changed.
class const CursorSelectionChangedEvent({
  /// The primary selection.
  required final Selection selection,

  /// The secondary selections.
  required final List<Selection> secondarySelections,

  /// The model version id.
  required final int modelVersionId,

  /// The old selections.
  required final List<Selection>? oldSelections,

  /// The model version id the that [oldSelections] refer to.
  required final int oldModelVersionId,

  /// Source of the call that caused the event. Possible sources include
  /// `'mouse'`, `'keyboard'`, and `'api'`.
  required final String source,
  required final CursorChangeReason reason,
});
