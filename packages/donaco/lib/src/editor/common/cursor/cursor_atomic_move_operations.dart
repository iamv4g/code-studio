import '../../../base/common/char_code.dart';
import '../core/cursor_columns.dart';

/// Where a move over the whitespace of a tab goes.
enum AtomicTabMoveDirection { left, right, nearest }

/// The visible column at a position, with the tab stop before it.
typedef WhitespaceVisibleColumn = ({
  int prevTabStopPosition,
  int prevTabStopVisibleColumn,
  int visibleColumn,
});

/// Get the visible column at [position]. If we get to a non-whitespace character
/// first or past the end of string then return null.
///
/// **Note** [position] and those in the return value are 0-based.
WhitespaceVisibleColumn? whitespaceVisibleColumn(
  String lineContent,
  int position,
  int tabSize,
) {
  final lineLength = lineContent.length;
  var visibleColumn = 0;
  var prevTabStopPosition = -1;
  var prevTabStopVisibleColumn = -1;
  for (var i = 0; i <= lineLength; i++) {
    if (i == position) {
      return (
        prevTabStopPosition: prevTabStopPosition,
        prevTabStopVisibleColumn: prevTabStopVisibleColumn,
        visibleColumn: visibleColumn,
      );
    }
    if (i == lineLength) break;
    if (visibleColumn % tabSize == 0) {
      prevTabStopPosition = i;
      prevTabStopVisibleColumn = visibleColumn;
    }
    final next = _afterWhitespace(
      lineContent.codeUnitAt(i),
      visibleColumn,
      tabSize,
    );
    if (next == null) return null;
    visibleColumn = next;
  }
  return null;
}

/// The visible column after [charCode], or null if that is no whitespace.
int? _afterWhitespace(int charCode, int visibleColumn, int tabSize) =>
    switch (charCode) {
      CharCode.space => visibleColumn + 1,
      // Skip to the next multiple of tabSize.
      CharCode.tab => nextRenderTabStop(visibleColumn, tabSize),
      _ => null,
    };

/// Return the position that should result from a move left, right or to the
/// nearest tab, if atomic tabs are enabled. Left and right are used for the
/// arrow key movements, nearest is used for mouse selection. It returns null if
/// atomic tabs are not relevant and you should fall back to normal behaviour.
///
/// **Note**: [position] and the return value are 0-based.
int? atomicTabPosition(
  String lineContent,
  int position,
  int tabSize,
  AtomicTabMoveDirection direction,
) {
  // Get the 0-based visible column corresponding to the position, or return
  // null if it is not in the initial whitespace.
  final start = whitespaceVisibleColumn(lineContent, position, tabSize);
  if (start == null) return null;
  final (:prevTabStopPosition, :prevTabStopVisibleColumn, :visibleColumn) =
      start;

  // Is the output left or right of the current position. The case for nearest
  // where it is the same as the current position is handled in the switch.
  final bool left;
  switch (direction) {
    case .left:
      left = true;
    case .right:
      left = false;
    case .nearest:
      // The code below assumes the output position is either left or right
      // of the input position. If it is the same, return immediately.
      if (visibleColumn % tabSize == 0) return position;
      // Go to the nearest indentation.
      left = visibleColumn % tabSize <= tabSize / 2;
  }

  final lineLength = lineContent.length;

  // If going left, we can just use the info about the last tab stop position and
  // last tab stop visible column that we computed in the first walk over the
  // whitespace.
  if (left) {
    if (prevTabStopPosition == -1) return null;
    // If the direction is left, we need to keep scanning right to ensure
    // that targetVisibleColumn + tabSize is before non-whitespace.
    // This is so that when we press left at the end of a partial
    // indentation it only goes one character. For example '      foo' with
    // tabSize 4, should jump from position 6 to position 5, not 4.
    final target = prevTabStopVisibleColumn + tabSize;
    var currentVisibleColumn = prevTabStopVisibleColumn;
    for (var i = prevTabStopPosition; i < lineLength; ++i) {
      // It is a full indentation.
      if (currentVisibleColumn == target) return prevTabStopPosition;

      final next = _afterWhitespace(
        lineContent.codeUnitAt(i),
        currentVisibleColumn,
        tabSize,
      );
      if (next == null) return null;
      currentVisibleColumn = next;
    }
    // Otherwise it must have been a partial indentation.
    return currentVisibleColumn == target ? prevTabStopPosition : null;
  }

  // We are going right.
  final targetVisibleColumn = nextRenderTabStop(visibleColumn, tabSize);

  // We can just continue from where whitespaceVisibleColumn got to.
  var currentVisibleColumn = visibleColumn;
  for (var i = position; i < lineLength; i++) {
    if (currentVisibleColumn == targetVisibleColumn) return i;

    final next = _afterWhitespace(
      lineContent.codeUnitAt(i),
      currentVisibleColumn,
      tabSize,
    );
    if (next == null) return null;
    currentVisibleColumn = next;
  }
  // This condition handles when the target column is at the end of the line.
  return currentVisibleColumn == targetVisibleColumn ? lineLength : null;
}
