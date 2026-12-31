import 'package:collection/collection.dart';

import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/editor_common.dart';
import '../../../common/model.dart';

/// Sorts the lines of [_selection]. The last one does not count if nothing of it is
/// selected.
///
/// [_compare] orders two lines, such as that of a [Collation]. Lines that are equal by
/// it stay in their order, or turn around if it [_isDescending].
class SortLinesCommand(
  final Selection _selection, {
  required final bool _isDescending,
  required final Comparator<String> _compare,
}) implements ICommand {
  ({Range range, String text})? _edit;
  String? _selectionId;

  @override
  bool get insertsAutoWhitespace => false;

  /// Whether the lines are not in order yet. It sorts them, and the command does not
  /// do it again.
  bool canRun(ITextModel model) => (_edit = _getEdit(model)) != null;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    if (_edit ?? _getEdit(model) case (:final range, :final text)) {
      builder.addEditOperation(range, text);
    }
    _selectionId = builder.trackSelection(_selection);
  }

  /// Null if the lines are in order.
  ({Range range, String text})? _getEdit(ITextModel model) {
    final Selection(startLineNumber: start, :endLineNumber, :endColumn) =
        _selection;
    final end = endColumn == 1 ? endLineNumber - 1 : endLineNumber;
    // Nothing to sort, as with many cursors that have a line each.
    if (start >= end) return null;

    final lines = [
      for (var line = start; line <= end; line++) model.getLineContent(line),
    ];
    var sorted = lines.toList();
    mergeSort(sorted, compare: _compare);
    if (_isDescending) sorted = sorted.reversed.toList();
    if (const ListEquality<String>().equals(lines, sorted)) return null;
    return (
      range: Range(start, 1, end, model.getLineMaxColumn(end)),
      text: sorted.join('\n'),
    );
  }

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) => helper.getTrackedSelection(_selectionId!);
}
