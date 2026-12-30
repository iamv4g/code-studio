import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/editor_common.dart';
import '../../../common/model.dart';

/// Copies the lines of [_selection], which then selects the lower or the upper of
/// the two.
///
/// With [_isNoop] it leaves the text as it is, because another cursor copies the
/// line. It still makes an edit, so that its cursor goes the same way.
class CopyLinesCommand(
  final Selection _selection, {
  required final bool _isCopyingDown,
  final bool _isNoop = false,
}) implements ICommand {
  String? _selectionId;
  int _startLineNumberDelta = 0;
  int _endLineNumberDelta = 0;

  @override
  bool get insertsAutoWhitespace => false;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    var selection = _selection;
    _startLineNumberDelta = 0;
    _endLineNumberDelta = 0;
    if (selection.startLineNumber < selection.endLineNumber &&
        selection.endColumn == 1) {
      // The last line does not count if nothing of it is selected.
      _endLineNumberDelta = 1;
      final line = selection.endLineNumber - 1;
      selection = selection.setEndPosition(line, model.getLineMaxColumn(line));
    }

    final Selection(startLineNumber: start, endLineNumber: end) = selection;
    final text = [
      for (var line = start; line <= end; line++) model.getLineContent(line),
    ].join('\n');
    if (text.isEmpty && _isCopyingDown) {
      // The place before an empty line is also the one behind it, so that the
      // selection does not move by itself.
      _startLineNumberDelta++;
      _endLineNumberDelta++;
    }

    final endOfLines = Position(end, model.getLineMaxColumn(end));
    if (_isNoop) {
      builder.addEditOperation(
        Range.fromPositions(endOfLines, Position(end + 1, 1)),
        end == model.lineCount ? '' : '\n',
      );
    } else if (_isCopyingDown) {
      builder.addEditOperation(Range(start, 1, start, 1), '$text\n');
    } else {
      builder.addEditOperation(Range.fromPositions(endOfLines), '\n$text');
    }
    _selectionId = builder.trackSelection(selection);
  }

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) {
    final result = helper.getTrackedSelection(_selectionId!);
    if (_startLineNumberDelta == 0 && _endLineNumberDelta == 0) return result;
    return .withDirection(
      result.startLineNumber + _startLineNumberDelta,
      _startLineNumberDelta == 0 ? result.startColumn : 1,
      result.endLineNumber + _endLineNumberDelta,
      _endLineNumberDelta == 0 ? result.endColumn : 1,
      _selection.direction,
    );
  }
}
