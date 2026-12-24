import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../../../base/common/strings.dart' as strings;
import '../../../base/common/uint.dart';
import '../core/cursor_columns.dart' as cursor_columns;
import '../core/position.dart';
import '../core/range.dart';
import '../cursor_common.dart';
import '../model.dart';
import 'cursor_atomic_move_operations.dart';

/// Where a move ends, with the visible columns that the line was too short for.
@immutable
class const CursorPosition(
  final int lineNumber,
  final int column,
  final int leftoverVisibleColumns,
);

/// The position before the character on the left of [position].
Position leftPosition(ICursorSimpleModel model, Position position) {
  final Position(:lineNumber, :column) = position;
  if (column > model.getLineMinColumn(lineNumber)) {
    return position.delta(
      0,
      -strings.prevCharLength(model.getLineContent(lineNumber), column - 1),
    );
  }
  if (lineNumber > 1) {
    return Position(lineNumber - 1, model.getLineMaxColumn(lineNumber - 1));
  }
  return position;
}

/// The position after the character on the right of [position].
Position rightPosition(ICursorSimpleModel model, Position position) {
  var Position(:lineNumber, :column) = position;
  if (column < model.getLineMaxColumn(lineNumber)) {
    column += strings.nextCharLength(
      model.getLineContent(lineNumber),
      column - 1,
    );
  } else if (lineNumber < model.lineCount) {
    lineNumber++;
    column = model.getLineMinColumn(lineNumber);
  }
  return model.normalizePosition(Position(lineNumber, column), .right);
}

/// Moves cursors in [model], which is the text or the view.
class const MoveOperations(
  final CursorConfiguration config,
  final ICursorSimpleModel model,
) {
  Position _leftPositionAtomicSoftTabs(Position position) {
    final Position(:lineNumber, :column) = position;
    if (column <= model.getLineIndentColumn(lineNumber)) {
      final newPosition = atomicTabPosition(
        model.getLineContent(lineNumber),
        column - 1,
        config.tabSize,
        .left,
      );
      if (newPosition != null &&
          newPosition + 1 >= model.getLineMinColumn(lineNumber)) {
        return Position(lineNumber, newPosition + 1);
      }
    }
    return leftPosition(model, position);
  }

  Position _left(Position position) => config.stickyTabStops
      ? _leftPositionAtomicSoftTabs(position)
      : leftPosition(model, position);

  /// [noOfColumns] must be either `1` or half of the length of the line (for
  /// half lines).
  SingleCursorState moveLeft(
    SingleCursorState cursor,
    int noOfColumns, {
    required bool inSelectionMode,
  }) {
    // If the user has a selection and does not want to extend it,
    // put the cursor at the beginning of the selection.
    final Position(
      :lineNumber,
      :column,
    ) = cursor.hasSelection && !inSelectionMode
        ? cursor.selection.startPosition
        // This has no effect if noOfColumns is 1.
        // It is ok to do so in the half-line scenario.
        : _left(_normalizedAfter(cursor.position, -(noOfColumns - 1), .left));
    return cursor.move(lineNumber, column, 0, inSelectionMode: inSelectionMode);
  }

  /// We clip the position before normalization, as normalization is not defined
  /// for possibly negative columns.
  Position _normalizedAfter(
    Position position,
    int deltaColumn,
    PositionAffinity affinity,
  ) => model.normalizePosition(
    _clipPositionColumn(position.delta(0, deltaColumn)),
    affinity,
  );

  /// Adjusts the column so that it is within min/max of the line.
  Position _clipPositionColumn(Position position) {
    final Position(:lineNumber, :column) = position;
    final minColumn = model.getLineMinColumn(lineNumber);
    return Position(
      lineNumber,
      column < minColumn
          ? minColumn
          : math.min(column, model.getLineMaxColumn(lineNumber)),
    );
  }

  Position _rightPositionAtomicSoftTabs(Position position) {
    final Position(:lineNumber, :column) = position;
    if (column < model.getLineIndentColumn(lineNumber)) {
      final newPosition = atomicTabPosition(
        model.getLineContent(lineNumber),
        column - 1,
        config.tabSize,
        .right,
      );
      if (newPosition != null) {
        return Position(lineNumber, newPosition + 1);
      }
    }
    return rightPosition(model, position);
  }

  /// The position on the right of [position], which can be the next tab stop.
  Position right(Position position) => config.stickyTabStops
      ? _rightPositionAtomicSoftTabs(position)
      : rightPosition(model, position);

  /// See [moveLeft].
  SingleCursorState moveRight(
    SingleCursorState cursor,
    int noOfColumns, {
    required bool inSelectionMode,
  }) {
    // If we are in selection mode, move right without selection cancels
    // selection and puts cursor at the end of the selection
    final Position(
      :lineNumber,
      :column,
    ) = cursor.hasSelection && !inSelectionMode
        ? cursor.selection.endPosition
        : right(_normalizedAfter(cursor.position, noOfColumns - 1, .right));
    return cursor.move(lineNumber, column, 0, inSelectionMode: inSelectionMode);
  }

  /// Moves [position] to [newLineNumber] and keeps its visible column. Where
  /// there is no such line it goes to the end of the text on that side with
  /// [allowMoveOnEdgeLine], and stays in its column without.
  CursorPosition vertical(
    Position position,
    int leftoverVisibleColumns,
    int newLineNumber, {
    required bool allowMoveOnEdgeLine,
    PositionAffinity? normalizationAffinity,
  }) {
    var Position(:lineNumber, :column) = position;
    final currentVisibleColumn =
        config.visibleColumnFromColumn(model, position) +
        leftoverVisibleColumns;
    final lineCount = model.lineCount;
    final wasAtEdgePosition = newLineNumber < lineNumber
        ? lineNumber == 1 && column == 1
        : lineNumber == lineCount &&
              column == model.getLineMaxColumn(lineNumber);

    lineNumber = newLineNumber;
    if (lineNumber < 1) {
      lineNumber = 1;
      column = allowMoveOnEdgeLine
          ? model.getLineMinColumn(lineNumber)
          : math.min(model.getLineMaxColumn(lineNumber), column);
    } else if (lineNumber > lineCount) {
      lineNumber = lineCount;
      column = allowMoveOnEdgeLine
          ? model.getLineMaxColumn(lineNumber)
          : math.min(model.getLineMaxColumn(lineNumber), column);
    } else {
      column = config.columnFromVisibleColumn(
        model,
        lineNumber,
        currentVisibleColumn,
      );
    }

    leftoverVisibleColumns = wasAtEdgePosition
        ? 0
        : currentVisibleColumn -
              cursor_columns.visibleColumnFromColumn(
                model.getLineContent(lineNumber),
                column,
                config.tabSize,
              );

    if (normalizationAffinity != null) {
      final newPosition = model.normalizePosition(
        Position(lineNumber, column),
        normalizationAffinity,
      );
      leftoverVisibleColumns += column - newPosition.column;
      Position(:lineNumber, :column) = newPosition;
    }
    return CursorPosition(lineNumber, column, leftoverVisibleColumns);
  }

  CursorPosition _down(
    Position position,
    int leftoverVisibleColumns,
    int count, {
    required bool allowMoveOnEdgeLine,
  }) => vertical(
    position,
    leftoverVisibleColumns,
    position.lineNumber + count,
    allowMoveOnEdgeLine: allowMoveOnEdgeLine,
    normalizationAffinity: .rightOfInjectedText,
  );

  SingleCursorState moveDown(
    SingleCursorState cursor,
    int linesCount, {
    required bool inSelectionMode,
  }) {
    // If we are in selection mode, move down acts relative to the end of
    // selection
    final Position(
      :lineNumber,
      :column,
    ) = cursor.hasSelection && !inSelectionMode
        ? cursor.selection.endPosition
        : cursor.position;

    var i = 0;
    CursorPosition r;
    do {
      r = _down(
        Position(lineNumber + i, column),
        cursor.leftoverVisibleColumns,
        linesCount,
        allowMoveOnEdgeLine: true,
      );
      final np = model.normalizePosition(
        Position(r.lineNumber, r.column),
        .none,
      );
      if (np.lineNumber > lineNumber) {
        break;
      }
    } while (i++ < 10 && lineNumber + i < model.lineCount);

    return cursor.move(
      r.lineNumber,
      r.column,
      r.leftoverVisibleColumns,
      inSelectionMode: inSelectionMode,
    );
  }

  /// Moves both ends of the selection one line down.
  SingleCursorState translateDown(SingleCursorState cursor) =>
      _translate(cursor, _down);

  SingleCursorState _translate(
    SingleCursorState cursor,
    CursorPosition Function(
      Position position,
      int leftoverVisibleColumns,
      int count, {
      required bool allowMoveOnEdgeLine,
    })
    move,
  ) {
    final selectionStart = move(
      cursor.selection.selectionStart,
      cursor.selectionStartLeftoverVisibleColumns,
      1,
      allowMoveOnEdgeLine: false,
    );
    final position = move(
      cursor.selection.position,
      cursor.leftoverVisibleColumns,
      1,
      allowMoveOnEdgeLine: false,
    );
    return SingleCursorState(
      Range.fromPositions(
        Position(selectionStart.lineNumber, selectionStart.column),
      ),
      .simple,
      selectionStart.leftoverVisibleColumns,
      Position(position.lineNumber, position.column),
      position.leftoverVisibleColumns,
    );
  }

  CursorPosition _up(
    Position position,
    int leftoverVisibleColumns,
    int count, {
    required bool allowMoveOnEdgeLine,
  }) => vertical(
    position,
    leftoverVisibleColumns,
    position.lineNumber - count,
    allowMoveOnEdgeLine: allowMoveOnEdgeLine,
    normalizationAffinity: .leftOfInjectedText,
  );

  SingleCursorState moveUp(
    SingleCursorState cursor,
    int linesCount, {
    required bool inSelectionMode,
  }) {
    // If we are in selection mode, move up acts relative to the beginning of
    // selection
    final r = _up(
      cursor.hasSelection && !inSelectionMode
          ? cursor.selection.startPosition
          : cursor.position,
      cursor.leftoverVisibleColumns,
      linesCount,
      allowMoveOnEdgeLine: true,
    );
    return cursor.move(
      r.lineNumber,
      r.column,
      r.leftoverVisibleColumns,
      inSelectionMode: inSelectionMode,
    );
  }

  /// Moves both ends of the selection one line up.
  SingleCursorState translateUp(SingleCursorState cursor) =>
      _translate(cursor, _up);

  /// Whether the line is empty or contains only whitespace.
  bool _isBlankLine(int lineNumber) =>
      model.getLineFirstNonWhitespaceColumn(lineNumber) == 0;

  SingleCursorState moveToPrevBlankLine(
    SingleCursorState cursor, {
    required bool inSelectionMode,
  }) {
    var lineNumber = cursor.position.lineNumber;

    // If our current line is blank, move to the previous non-blank line
    while (lineNumber > 1 && _isBlankLine(lineNumber)) {
      lineNumber--;
    }

    // Find the previous blank line
    while (lineNumber > 1 && !_isBlankLine(lineNumber)) {
      lineNumber--;
    }

    return cursor.move(
      lineNumber,
      model.getLineMinColumn(lineNumber),
      0,
      inSelectionMode: inSelectionMode,
    );
  }

  SingleCursorState moveToNextBlankLine(
    SingleCursorState cursor, {
    required bool inSelectionMode,
  }) {
    final lineCount = model.lineCount;
    var lineNumber = cursor.position.lineNumber;

    // If our current line is blank, move to the next non-blank line
    while (lineNumber < lineCount && _isBlankLine(lineNumber)) {
      lineNumber++;
    }

    // Find the next blank line
    while (lineNumber < lineCount && !_isBlankLine(lineNumber)) {
      lineNumber++;
    }

    return cursor.move(
      lineNumber,
      model.getLineMinColumn(lineNumber),
      0,
      inSelectionMode: inSelectionMode,
    );
  }

  /// Moves to the first character of the line that is no whitespace, or from
  /// there to the start of the line.
  SingleCursorState moveToBeginningOfLine(
    SingleCursorState cursor, {
    required bool inSelectionMode,
  }) {
    final lineNumber = cursor.position.lineNumber;
    final minColumn = model.getLineMinColumn(lineNumber);
    final firstNonBlankColumn = switch (model.getLineFirstNonWhitespaceColumn(
      lineNumber,
    )) {
      0 => minColumn,
      final column => column,
    };

    return cursor.move(
      lineNumber,
      cursor.position.column == firstNonBlankColumn
          ? minColumn
          : firstNonBlankColumn,
      0,
      inSelectionMode: inSelectionMode,
    );
  }

  /// With [sticky] the cursor stays at the end of the lines when it moves up or
  /// down later.
  SingleCursorState moveToEndOfLine(
    SingleCursorState cursor, {
    required bool inSelectionMode,
    required bool sticky,
  }) {
    final lineNumber = cursor.position.lineNumber;
    final maxColumn = model.getLineMaxColumn(lineNumber);
    return cursor.move(
      lineNumber,
      maxColumn,
      sticky ? kMaxSafeSmallInteger - maxColumn : 0,
      inSelectionMode: inSelectionMode,
    );
  }

  SingleCursorState moveToBeginningOfBuffer(
    SingleCursorState cursor, {
    required bool inSelectionMode,
  }) => cursor.move(1, 1, 0, inSelectionMode: inSelectionMode);

  SingleCursorState moveToEndOfBuffer(
    SingleCursorState cursor, {
    required bool inSelectionMode,
  }) {
    final lastLineNumber = model.lineCount;
    return cursor.move(
      lastLineNumber,
      model.getLineMaxColumn(lastLineNumber),
      0,
      inSelectionMode: inSelectionMode,
    );
  }
}
