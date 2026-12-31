import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../../../base/common/strings.dart' as strings;
import '../../../common/core/edit_operation.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/model.dart';

/// Selections that touch, by their indexes, and all that they have together.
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
    if (blocks.lastOrNull case (:final range, :final indexes)
        when selection.startPosition.isBeforeOrEqual(range.endPosition)) {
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
/// Selections that touch move as one. A selection of several lines stays, and what
/// touches it, and so does one at the end of its line.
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
    // each takes only what is between them.
    final neighbor = isLeft
        ? (i == 0 ? null : blocks[i - 1].range)
        : blocks.elementAtOrNull(i + 1)?.range;
    final int from, to;
    if (isLeft) {
      final limit = neighbor?.endLineNumber == lineNumber
          ? neighbor!.endColumn
          : 1;
      to = startColumn;
      from = math.max(limit, to - strings.prevCharLength(line, to - 1));
    } else {
      final limit = neighbor?.startLineNumber == lineNumber
          ? neighbor!.startColumn
          : line.length + 1;
      from = endColumn;
      to = math.min(limit, from + strings.nextCharLength(line, from - 1));
    }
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
