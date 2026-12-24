import 'dart:math' as math;

import '../core/position.dart';
import '../core/range.dart';
import '../cursor_common.dart';

/// Selects the same visible columns in several lines, with a cursor for each.
class const ColumnSelection(
  final CursorConfiguration config,
  final ICursorSimpleModel model,
) {
  ColumnSelectResult columnSelect({
    required int fromLineNumber,
    required int fromVisibleColumn,
    required int toLineNumber,
    required int toVisibleColumn,
  }) {
    final lineCount = (toLineNumber - fromLineNumber).abs() + 1;
    final reversed = fromLineNumber > toLineNumber;
    final isRtl = fromVisibleColumn > toVisibleColumn;
    final isLtr = fromVisibleColumn < toVisibleColumn;

    final result = <SingleCursorState>[];

    for (var i = 0; i < lineCount; i++) {
      final lineNumber = fromLineNumber + (reversed ? -i : i);

      final startColumn = config.columnFromVisibleColumn(
        model,
        lineNumber,
        fromVisibleColumn,
      );
      final endColumn = config.columnFromVisibleColumn(
        model,
        lineNumber,
        toVisibleColumn,
      );
      final start = Position(lineNumber, startColumn);
      final end = Position(lineNumber, endColumn);

      // Without a width every line has a cursor.
      if (isLtr || isRtl) {
        final visibleStartColumn = config.visibleColumnFromColumn(model, start);
        final visibleEndColumn = config.visibleColumnFromColumn(model, end);

        if (isLtr &&
            (visibleStartColumn > toVisibleColumn ||
                visibleEndColumn < fromVisibleColumn)) {
          continue;
        }

        if (isRtl &&
            (visibleEndColumn > fromVisibleColumn ||
                visibleStartColumn < toVisibleColumn)) {
          continue;
        }
      }

      result.add(
        SingleCursorState(Range.fromPositions(start), .simple, 0, end, 0),
      );
    }

    if (result.isEmpty) {
      // We are after all the lines, so add cursor at the end of each line
      for (var i = 0; i < lineCount; i++) {
        final lineNumber = fromLineNumber + (reversed ? -i : i);
        final end = Position(lineNumber, model.getLineMaxColumn(lineNumber));
        result.add(
          SingleCursorState(Range.fromPositions(end), .simple, 0, end, 0),
        );
      }
    }

    return ColumnSelectResult(
      viewStates: result,
      reversed: reversed,
      fromLineNumber: fromLineNumber,
      fromVisualColumn: fromVisibleColumn,
      toLineNumber: toLineNumber,
      toVisualColumn: toVisibleColumn,
    );
  }

  ColumnSelectResult _moveEnd(
    ColumnSelectData previous, {
    int? toLineNumber,
    int? toVisibleColumn,
  }) => columnSelect(
    fromLineNumber: previous.fromViewLineNumber,
    fromVisibleColumn: previous.fromViewVisualColumn,
    toLineNumber: toLineNumber ?? previous.toViewLineNumber,
    toVisibleColumn: toVisibleColumn ?? previous.toViewVisualColumn,
  );

  ColumnSelectResult columnSelectLeft(ColumnSelectData prevColumnSelectData) {
    final toViewVisualColumn = prevColumnSelectData.toViewVisualColumn;
    return _moveEnd(
      prevColumnSelectData,
      toVisibleColumn: toViewVisualColumn > 0
          ? toViewVisualColumn - 1
          : toViewVisualColumn,
    );
  }

  ColumnSelectResult columnSelectRight(ColumnSelectData prevColumnSelectData) {
    final ColumnSelectData(
      :fromViewLineNumber,
      :toViewLineNumber,
      :toViewVisualColumn,
    ) = prevColumnSelectData;
    final minViewLineNumber = math.min(fromViewLineNumber, toViewLineNumber);
    final maxViewLineNumber = math.max(fromViewLineNumber, toViewLineNumber);
    // One line that is longer is enough.
    for (
      var lineNumber = minViewLineNumber;
      lineNumber <= maxViewLineNumber;
      lineNumber++
    ) {
      final lineMaxVisualViewColumn = config.visibleColumnFromColumn(
        model,
        Position(lineNumber, model.getLineMaxColumn(lineNumber)),
      );
      if (toViewVisualColumn < lineMaxVisualViewColumn) {
        return _moveEnd(
          prevColumnSelectData,
          toVisibleColumn: toViewVisualColumn + 1,
        );
      }
    }

    return _moveEnd(prevColumnSelectData);
  }

  ColumnSelectResult columnSelectUp(
    ColumnSelectData prevColumnSelectData, {
    required bool isPaged,
  }) => _moveEnd(
    prevColumnSelectData,
    toLineNumber: math.max(
      1,
      prevColumnSelectData.toViewLineNumber - (isPaged ? config.pageSize : 1),
    ),
  );

  ColumnSelectResult columnSelectDown(
    ColumnSelectData prevColumnSelectData, {
    required bool isPaged,
  }) => _moveEnd(
    prevColumnSelectData,
    toLineNumber: math.min(
      model.lineCount,
      prevColumnSelectData.toViewLineNumber + (isPaged ? config.pageSize : 1),
    ),
  );
}

/// The cursors of a selection of columns, and where it goes from and to.
class const ColumnSelectResult({
  required final List<SingleCursorState> viewStates,
  required final bool reversed,
  required final int fromLineNumber,
  required final int fromVisualColumn,
  required final int toLineNumber,
  required final int toVisualColumn,
});
