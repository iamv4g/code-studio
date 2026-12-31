import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../../../base/common/collation.dart';
import '../../../../base/common/strings.dart' as strings;
import '../../../common/commands/replace_command.dart';
import '../../../common/core/edit_operation.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/editor_common.dart';
import '../../../common/model.dart';
import 'sort_lines_command.dart';

/// Edits, and where the cursors are afterwards, the primary one first. Without
/// [selections] they go with the text.
typedef EditsWithCursors = ({
  List<SingleEditOperation> edits,
  List<Selection>? selections,
});

bool _isEmpty(ITextModel model) =>
    model.lineCount == 1 && model.getLineMaxColumn(1) == 1;

/// The last line that has something of [selection].
int _lastLineOf(Selection selection) =>
    selection.startLineNumber < selection.endLineNumber &&
        selection.endColumn == 1
    ? selection.endLineNumber - 1
    : selection.endLineNumber;

/// Lines that belong together, and the selections in them by their index.
typedef _Block = ({int start, int end, List<int> selections});

/// The lines of [selections] up to [getEnd], in the order of the text. Those with a
/// line in common are one block.
List<_Block> _blocksOf(
  List<Selection> selections,
  int Function(Selection selection) getEnd,
) {
  final blocks = <_Block>[];
  for (final i in _orderInText(selections)) {
    final start = selections[i].startLineNumber;
    final end = getEnd(selections[i]);
    if (blocks.lastOrNull case final last? when last.end >= start) {
      blocks.last = (
        start: last.start,
        end: math.max(last.end, end),
        selections: last.selections..add(i),
      );
    } else {
      blocks.add((start: start, end: end, selections: [i]));
    }
  }
  return blocks;
}

/// Whether there is no more than one line with a cursor or a selection. Commands
/// that need more lines take all of the text then.
bool _areInOneLine(List<Selection> selections) {
  final line = selections.first.startLineNumber;
  return selections.every(
    (selection) =>
        selection.startLineNumber == line && selection.endLineNumber == line,
  );
}

/// Deletes the lines of [selections]. Null if the text is empty.
EditsWithCursors? deleteLines(ITextModel model, List<Selection> selections) {
  if (_isEmpty(model)) return null;
  final blocks = [
    for (final selection in selections)
      (
        start: selection.startLineNumber,
        end: _lastLineOf(selection),
        column: selection.positionColumn,
      ),
  ];
  // Of two with the same lines the one that was there first says the column.
  mergeSort(
    blocks,
    compare: (a, b) => a.start == b.start ? a.end - b.end : a.start - b.start,
  );

  final edits = <SingleEditOperation>[];
  final cursors = <Selection>[];
  final lineCount = model.lineCount;
  var deletedLines = 0;
  void delete(({int start, int end, int column}) block) {
    final (:start, :end, :column) = block;
    final range = end < lineCount
        ? Range(start, 1, end + 1, 1)
        : start > 1
        ? Range(
            start - 1,
            model.getLineMaxColumn(start - 1),
            end,
            model.getLineMaxColumn(end),
          )
        : Range(1, 1, end, model.getLineMaxColumn(end));
    edits.add(.new(range: range, text: null));
    cursors.add(
      .fromPositions(Position(range.startLineNumber - deletedLines, column)),
    );
    deletedLines += end - start + 1;
  }

  var previous = blocks.first;
  for (final block in blocks.skip(1)) {
    if (previous.end + 1 >= block.start) {
      previous = (
        start: previous.start,
        // One can be inside of the other.
        end: math.max(previous.end, block.end),
        column: previous.column,
      );
    } else {
      delete(previous);
      previous = block;
    }
  }
  delete(previous);
  return (edits: edits, selections: cursors);
}

/// Keeps only the first of equal lines within each selection, or in the text.
EditsWithCursors? deleteDuplicateLines(
  ITextModel model,
  List<Selection> selections,
) {
  if (_isEmpty(model)) return null;
  final isAll = _areInOneLine(selections);
  final blocks = isAll
      ? [(start: 1, end: model.lineCount, selections: const <int>[])]
      : _blocksOf(selections, (selection) => selection.endLineNumber);
  final edits = <SingleEditOperation>[];
  final cursors = selections.toList();
  var deletedLines = 0;
  for (final (:start, :end, selections: inBlock) in blocks) {
    final lines = {
      for (var line = start; line <= end; line++) model.getLineContent(line),
    };
    edits.add(
      .new(
        range: Range(start, 1, end, model.getLineMaxColumn(end)),
        text: lines.join('\n'),
      ),
    );
    final newStart = start - deletedLines;
    for (final i in inBlock) {
      cursors[i] = Selection(
        newStart,
        1,
        newStart + lines.length - 1,
        lines.last.length + 1,
      );
    }
    deletedLines += end - start + 1 - lines.length;
  }
  return (edits: edits, selections: isAll ? null : cursors);
}

List<int> _orderInText(List<Selection> selections) {
  final order = [for (var i = 0; i < selections.length; i++) i];
  mergeSort(
    order,
    compare: (a, b) =>
        Range.compareRangesUsingStarts(selections[a], selections[b]),
  );
  return order;
}

/// Sorts the lines of each selection, or those of the text. Null for a selection whose
/// lines are in order, and for one that has a line in common with another one, whose
/// command sorts its lines too.
List<ICommand?> sortLines(
  ITextModel model,
  List<Selection> selections, {
  required bool isDescending,
  Comparator<String>? compare,
}) {
  final commands = List<ICommand?>.filled(selections.length, null);
  // One for all, as it reads its tables only once.
  final compareLines = compare ?? Collation().compare;
  ICommand? sort(Selection selection) {
    final command = SortLinesCommand(
      selection,
      isDescending: isDescending,
      compare: compareLines,
    );
    return command.canRun(model) ? command : null;
  }

  if (_areInOneLine(selections)) {
    final end = model.lineCount;
    commands[0] = sort(Selection(1, 1, end, model.getLineMaxColumn(end)));
  } else {
    for (final (:start, :end, selections: inBlock) in _blocksOf(
      selections,
      _lastLineOf,
    )) {
      commands[inBlock.first] = sort(
        inBlock.length == 1
            ? selections[inBlock.first]
            : Selection(start, 1, end, model.getLineMaxColumn(end)),
      );
    }
  }
  return commands;
}

/// Turns the lines of each selection around, or those of the text.
EditsWithCursors reverseLines(ITextModel model, List<Selection> selections) {
  final blocks = _areInOneLine(selections)
      ? [
          (
            start: 1,
            end: model.lineCount,
            selections: [for (var i = 0; i < selections.length; i++) i],
          ),
        ]
      : _blocksOf(selections, _lastLineOf);
  final edits = <SingleEditOperation>[];
  final cursors = selections.toList();
  for (final (:start, end: lastLine, selections: inBlock) in blocks) {
    // An empty line at the end of the text stays there.
    final end =
        lastLine == model.lineCount &&
            start < lastLine &&
            model.getLineMaxColumn(lastLine) == 1
        ? lastLine - 1
        : lastLine;
    edits.add(
      .new(
        range: Range(start, 1, end, model.getLineMaxColumn(end)),
        text: [
          for (var line = end; line >= start; line--)
            model.getLineContent(line),
        ].join('\n'),
      ),
    );
    int moved(int line) => line <= end ? end - line + start : line;
    // A cursor stays in its line, and a selection has the same lines, but now the
    // other end comes first.
    for (final i in inBlock) {
      final Selection(
        :selectionStartLineNumber,
        :selectionStartColumn,
        :positionLineNumber,
        :positionColumn,
      ) = selections[i];
      cursors[i] = Selection(
        moved(selectionStartLineNumber),
        selectionStartColumn,
        moved(positionLineNumber),
        positionColumn,
      );
    }
  }
  return (edits: edits, selections: cursors);
}

/// Deletes what is before each cursor in its line, or the line break before it.
EditsWithCursors deleteAllLeft(ITextModel model, List<Selection> selections) =>
    _deleteRanges(selections.first, [
      for (final i in _orderInText(selections))
        switch (selections[i]) {
          Selection(isEmpty: true, startColumn: 1, startLineNumber: final line)
              when line > 1 =>
            Range(line - 1, model.getLineMaxColumn(line - 1), line, 1),
          final selection => selection.setStartPosition(
            selection.startLineNumber,
            1,
          ),
        },
    ]);

/// Deletes what is behind each cursor in its line, or the line break behind it. Of
/// a selection only what is selected goes away.
EditsWithCursors deleteAllRight(ITextModel model, List<Selection> selections) {
  final ranges = [
    for (final selection in selections)
      if (selection case Selection(
        isEmpty: true,
        startLineNumber: final line,
        startColumn: final column,
      ))
        switch (model.getLineMaxColumn(line)) {
          final maxColumn when column == maxColumn && line < model.lineCount =>
            Range(line, column, line + 1, 1),
          final maxColumn => Range(line, column, line, maxColumn),
        }
      else
        selection,
  ];
  mergeSort(ranges, compare: Range.compareRangesUsingStarts);
  return _deleteRanges(selections.first, ranges);
}

/// Deletes [sorted], with a cursor at the place of each. The one of [primary] is
/// the primary one.
EditsWithCursors _deleteRanges(Selection primary, List<Range> sorted) {
  final ranges = <Range>[];
  for (final range in sorted) {
    if (ranges.isNotEmpty && ranges.last.intersectRanges(range) != null) {
      ranges.last = ranges.last.plusRange(range);
    } else {
      ranges.add(range);
    }
  }

  Selection? primaryCursor;
  final cursors = <Selection>[];
  var deletedLines = 0;
  // Where the range before ended, and where that is now.
  var end = ranges.first.startPosition;
  var endNow = end;
  for (final range in ranges) {
    endNow = Position(
      range.startLineNumber - deletedLines,
      range.startLineNumber == end.lineNumber
          ? endNow.column + range.startColumn - end.column
          : range.startColumn,
    );
    end = range.endPosition;
    deletedLines += range.endLineNumber - range.startLineNumber;
    final cursor = Selection.fromPositions(endNow);
    if (range.intersectRanges(primary) != null) {
      primaryCursor = cursor;
    } else {
      cursors.add(cursor);
    }
  }
  return (
    edits: [
      for (final range in ranges) SingleEditOperation(range: range, text: null),
    ],
    selections: [?primaryCursor, ...cursors],
  );
}

/// Joins the lines of each selection, or the line of a cursor with the next one,
/// with one space in place of the white space between them.
EditsWithCursors joinLines(ITextModel model, List<Selection> selections) {
  final edits = <SingleEditOperation>[];
  final cursors = <Selection>[];
  final (primary: primary, blocks: blocks) = _blocksToJoin(selections);
  var primaryCursor = primary;
  var deletedLines = 0;
  for (final selection in blocks) {
    final Selection(
      :startLineNumber,
      :startColumn,
      :endLineNumber,
      :endColumn,
    ) = selection;
    final lastLine = selection.isSingleLine
        ? math.min(startLineNumber + 1, model.lineCount)
        : endLineNumber;
    final range = Range(
      startLineNumber,
      1,
      lastLine,
      model.getLineMaxColumn(lastLine),
    );
    if (!range.isEmpty) {
      final joined = _JoinedLines(model.getLineContent(startLineNumber));
      for (var line = startLineNumber + 1; line <= lastLine; line++) {
        joined.add(
          model.getLineContent(line),
          model.getLineFirstNonWhitespaceColumn(line) - 1,
        );
      }
      edits.add(.new(range: range, text: joined.toString()));
      final line = startLineNumber - deletedLines;
      final Selection cursor;
      if (selection.isEmpty) {
        cursor = .fromPositions(Position(line, joined.lastJoint + 1));
      } else {
        // An end in the white space that goes away is where the text begins.
        var end = endColumn;
        if (!selection.isSingleLine) {
          final maxColumn = model.getLineMaxColumn(lastLine);
          final first = model.getLineFirstNonWhitespaceColumn(lastLine);
          end = math.max(end, first == 0 ? maxColumn : first);
          end += joined.length + 1 - maxColumn;
        }
        cursor = .new(line, math.min(startColumn, end), line, end);
      }
      if (range.intersectRanges(primary) != null) {
        primaryCursor = cursor;
      } else {
        cursors.add(cursor);
      }
    }
    deletedLines += lastLine - startLineNumber;
  }
  return (edits: edits, selections: [primaryCursor, ...cursors]);
}

/// What to join, in the order of the text and without a line in two of them, and
/// the primary cursor, which is another one if its own is left out.
({Selection primary, List<Selection> blocks}) _blocksToJoin(
  List<Selection> selections,
) {
  var primary = selections.first;
  final blocks = <Selection>[];
  final order = _orderInText(selections);
  var previous = selections[order.first];
  for (final i in order.skip(1)) {
    final selection = selections[i];
    // The next line belongs to one that is in a single line.
    final lastLine = previous.endLineNumber + (previous.isSingleLine ? 1 : 0);
    if (selection.startLineNumber > lastLine) {
      blocks.add(previous);
      previous = selection;
    } else if (previous.isEmpty &&
        selection.startLineNumber == previous.endLineNumber) {
      if (primary == previous) primary = selection;
      previous = selection;
    } else {
      final end = previous.endPosition.isBefore(selection.endPosition)
          ? selection.endPosition
          : previous.endPosition;
      previous = .fromPositions(previous.startPosition, end);
    }
  }
  blocks.add(previous);
  return (primary: primary, blocks: blocks);
}

/// Lines that become one. It only looks at the end of what is there, so that many
/// lines take no longer than their characters.
class _JoinedLines(String first) {
  final List<String> _parts = [first];

  int length = first.length;

  /// Where the last line begins that had something in it, with the space before it.
  /// The end if there was none.
  int get lastJoint => length - _lastPart;
  int _lastPart = 0;

  /// Adds [line] without the first [indentation] characters, of which there are -1
  /// if it has nothing but white space.
  void add(String line, int indentation) {
    if (indentation < 0) {
      _lastPart = 0;
      return;
    }
    final hasBefore = length > 0;
    final hadSpace = hasBefore && _removeSpaceAtEnd();
    final text = line.substring(indentation);
    if (hasBefore) _append(' ');
    _append(text);
    _lastPart = text.length + (hasBefore && !hadSpace ? 1 : 0);
  }

  void _append(String text) {
    _parts.add(text);
    length += text.length;
  }

  /// Removes the white space at the end if the last of it is a space or a tab.
  bool _removeSpaceAtEnd() {
    final last = _parts.lastWhere((part) => part.isNotEmpty);
    if (!last.endsWith(' ') && !last.endsWith('\t')) return false;
    while (_parts.isNotEmpty) {
      final part = _parts.removeLast();
      var end = part.length;
      while (end > 0 && strings.isTrimmed(part.codeUnitAt(end - 1))) {
        end--;
      }
      length -= part.length;
      if (end > 0) {
        _append(part.substring(0, end));
        break;
      }
    }
    return true;
  }

  @override
  String toString() => _parts.join();
}

/// Exchanges the characters before and behind each cursor, or the one before it and
/// the line break behind it. Null for a selection, which stays as it is, and for a
/// cursor at the end of the text.
List<ICommand?> transposeLetters(
  ITextModel model,
  List<Selection> selections,
) => [
  for (final selection in selections)
    selection.isEmpty ? _transposeAt(model, selection.position) : null,
];

ICommand? _transposeAt(ITextModel model, Position position) {
  final Position(:lineNumber, :column) = position;
  final line = model.getLineContent(lineNumber);
  final offset = column - 1;
  final start = offset == 0 ? 0 : offset - strings.prevCharLength(line, offset);
  final before = line.substring(start, offset);
  if (offset == line.length) {
    return lineNumber == model.lineCount
        ? null
        : ReplaceCommand(
            Range(lineNumber, start + 1, lineNumber + 1, 1),
            '\n$before',
          );
  }
  final end = offset + strings.nextCharLength(line, offset);
  return ReplaceCommandThatPreservesSelection(
    Range(lineNumber, start + 1, lineNumber, end + 1),
    line.substring(offset, end) + before,
    Selection(lineNumber, end + 1, lineNumber, end + 1),
  );
}
