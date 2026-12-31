import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../../../base/common/strings.dart' as strings;
import '../../../common/core/edit_operation.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/model.dart';

/// Selections in one line that touch, or any that overlap, by their indexes, and all
/// that they have together.
typedef _Block = ({Range range, List<int> indexes});

List<_Block> _blocksOf(List<Selection> selections) {
  final order = List.generate(selections.length, (i) => i);
  mergeSort(
    order,
    compare: (a, b) =>
        Range.compareRangesUsingStarts(selections[a], selections[b]),
  );
  final blocks = <_Block>[];
  for (final index in order) {
    final selection = selections[index];
    final start = selection.startPosition;
    bool isTouchedBy(int index) =>
        selections[index].isSingleLine &&
        selections[index].endPosition == start;
    if (blocks.lastOrNull case (:final range, :final indexes)
        when start.isBefore(range.endPosition) ||
            start == range.endPosition &&
                selection.isSingleLine &&
                indexes.reversed.any(isTouchedBy)) {
      blocks.last = (
        range: range.plusRange(selection),
        indexes: indexes..add(index),
      );
    } else {
      blocks.add((range: selection, indexes: [index]));
    }
  }
  return blocks;
}

/// Moves the text of each selection by one character to the left, or to the right:
/// the character that is there goes to the other side.
///
/// Selections in one line that touch move as one. A selection of several lines stays,
/// and what is within it. It also holds a selection beside it that would take a
/// character out of it.
({List<SingleEditOperation> edits, List<Selection> selections})
moveSelectedText(
  ITextModel model,
  List<Selection> selections, {
  required bool isLeft,
}) {
  final edits = <SingleEditOperation>[];
  final moved = selections.toList();
  final blocks = _blocksOf(selections);
  for (var i = 0; i < blocks.length; i++) {
    final (:range, :indexes) = blocks[i];
    if (!range.isSingleLine || range.isEmpty) continue;
    final Range(startLineNumber: lineNumber, :startColumn, :endColumn) = range;
    final line = model.getLineContent(lineNumber);
    if (isLeft ? startColumn == 1 : endColumn > line.length) continue;

    // Two selections can be in one character, such as an emoji of several. Then
    // each takes only what is between them. Between this one and a selection of
    // several lines there can be nothing.
    final neighbor = isLeft
        ? (i == 0 ? null : blocks[i - 1].range)
        : blocks.elementAtOrNull(i + 1)?.range;
    final int from, to;
    if (isLeft) {
      to = startColumn;
      final start = to - strings.prevCharLength(line, to - 1);
      from = neighbor != null && neighbor.endLineNumber == lineNumber
          ? math.max(neighbor.endColumn, start)
          : start;
    } else {
      from = endColumn;
      final end = from + strings.nextCharLength(line, from - 1);
      to = neighbor != null && neighbor.startLineNumber == lineNumber
          ? math.min(neighbor.startColumn, end)
          : end;
    }
    if (from == to) continue;
    final otherSide = isLeft ? endColumn : startColumn;
    edits
      ..add(.delete(Range(lineNumber, from, lineNumber, to)))
      ..add(
        .replace(
          Range(lineNumber, otherSide, lineNumber, otherSide),
          line.substring(from - 1, to - 1),
        ),
      );
    final delta = isLeft ? from - to : to - from;
    for (final index in indexes) {
      final Selection(:startColumn, :endColumn) = selections[index];
      moved[index] = Selection(
        lineNumber,
        startColumn + delta,
        lineNumber,
        endColumn + delta,
      );
    }
  }
  return (edits: edits, selections: moved);
}
