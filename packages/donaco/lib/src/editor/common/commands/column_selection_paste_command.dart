import 'dart:math' as math;

import '../core/cursor_columns.dart' as cursor_columns;
import '../core/range.dart';
import '../core/selection.dart';
import '../editor_common.dart';
import '../model.dart';
import 'replace_command.dart';

/// Pastes the lines of [_text] as a block, one below the other.
class const ColumnSelectionPasteCommand(
  final Selection _selection,
  final List<String> _text, {
  required final int _tabSize,
  required final bool _overtype,
}) implements ICommand {
  @override
  bool get insertsAutoWhitespace => false;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    final visibleColumn = cursor_columns.visibleColumnFromColumn(
      model.getLineContent(_selection.startLineNumber),
      _selection.startColumn,
      _tabSize,
    );
    final text = _padTextToBlockWidth(visibleColumn);
    final lineCount = model.lineCount;

    for (final (i, line) in text.indexed) {
      final lineNumber = _selection.endLineNumber + i;
      if (lineNumber > lineCount) {
        final padding = ' ' * visibleColumn;
        builder.addTrackedEditOperation(
          Range.fromPositions(model.fullModelRange.endPosition),
          [for (final line in text.skip(i)) '\n$padding$line'].join(),
        );
        break;
      }

      if (i == 0) {
        _replace(model, builder, _selection, line);
        continue;
      }
      final content = model.getLineContent(lineNumber);
      final column = cursor_columns.columnFromVisibleColumn(
        content,
        visibleColumn,
        _tabSize,
      );
      // Not a positive number if the line reaches the column, for which there is
      // no space either.
      final missing = column == content.length + 1
          ? visibleColumn -
                cursor_columns.visibleColumnFromColumn(
                  content,
                  column,
                  _tabSize,
                )
          : 0;
      _replace(
        model,
        builder,
        Range(lineNumber, column, lineNumber, column),
        '${' ' * missing}$line',
      );
    }
  }

  void _replace(
    ITextModel model,
    IEditOperationBuilder builder,
    Range range,
    String text,
  ) {
    // A line is empty only if the whole block is, for which upstream throws in
    // this mode if something is selected.
    final command = _overtype && text.isNotEmpty
        ? ReplaceOvertypeCommand(range, text)
        : ReplaceCommand(range, text);
    command.getEditOperations(model, builder);
  }

  /// The lines with as many spaces behind them as they need to end at the same
  /// column when they start at [visibleColumn].
  List<String> _padTextToBlockWidth(int visibleColumn) {
    final prefix = ' ' * visibleColumn;
    final ends = [
      for (final line in _text)
        cursor_columns.visibleColumnFromColumn(
          '$prefix$line',
          visibleColumn + line.length + 1,
          _tabSize,
        ),
    ];
    final blockEnd = ends.fold(visibleColumn, math.max);
    return [
      for (final (i, line) in _text.indexed)
        '$line${' ' * (blockEnd - ends[i])}',
    ];
  }

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) => .fromPositions(helper.inverseEditOperations.last.range.endPosition);
}
