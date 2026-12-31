import 'package:collection/collection.dart';

import '../../../base/common/strings.dart' as strings;
import '../commands/replace_command.dart';
import '../config/editor_options.dart';
import '../core/cursor_columns.dart' as cursor_columns;
import '../core/position.dart';
import '../core/range.dart';
import '../core/selection.dart';
import '../cursor_common.dart';
import '../editor_common.dart';
import '../languages/language_configuration.dart';
import 'command_executor.dart' show SkipCommand;
import 'cursor_move_operations.dart';

/// The commands of an operation, one for each cursor, and whether it starts a
/// new step to undo.
typedef DeleteResult = ({
  bool shouldPushStackElementBefore,
  List<ICommand?> commands,
});

/// Whether each of [selections] is a cursor in the middle of a pair, all of
/// which are deleted together.
bool isAutoClosingPairDelete(
  ICursorSimpleModel model,
  List<Selection> selections, {
  required EditorAutoClosingEditStrategy autoClosingDelete,
  required EditorAutoClosingStrategy autoClosingBrackets,
  required EditorAutoClosingStrategy autoClosingQuotes,
  required AutoClosingPairs autoClosingPairs,
  required List<Range> autoClosedCharacters,
}) {
  if (autoClosingDelete == .never ||
      autoClosingDelete == .auto && autoClosedCharacters.isEmpty) {
    return false;
  }

  /// Must delete the pair only if it was automatically inserted by the editor
  final Set<Position>? autoClosed = autoClosingDelete == .auto
      ? {for (final range in autoClosedCharacters) range.startPosition}
      : null;

  bool isInPair(Selection selection) {
    if (!selection.isEmpty) return false;

    final Position(:lineNumber, :column) = selection.position;
    final lineText = model.getLineContent(lineNumber);
    if (column < 2 || column >= lineText.length + 1) return false;

    final character = lineText[column - 2];
    final strategy = isQuote(character)
        ? autoClosingQuotes
        : autoClosingBrackets;
    if (strategy == .never) return false;

    final afterCharacter = lineText[column - 1];
    return (autoClosingPairs.autoClosingPairsOpenByEnd[character] ?? const [])
            .any(
              (pair) => pair.open == character && pair.close == afterCharacter,
            ) &&
        (autoClosed == null || autoClosed.contains(selection.position));
  }

  return selections.every(isInPair);
}

/// Deletes what is next to the cursors in [model], or what they select.
class const DeleteOperations(
  final CursorConfiguration config,
  final ICursorSimpleModel model,
) {
  DeleteResult deleteRight(
    EditOperationType prevEditOperationType,
    List<Selection> selections,
  ) => _delete(
    selections,
    _getDeleteRightRange,
    startsNewStep: prevEditOperationType != .deletingRight,
  );

  DeleteResult _delete(
    List<Selection> selections,
    Range Function(Selection selection) getRange, {
    required bool startsNewStep,
  }) {
    final commands = <ICommand?>[];
    for (final selection in selections) {
      final range = getRange(selection);
      if (range.isEmpty) {
        // Probably at the beginning or the end of the file => ignore
        commands.add(null);
        continue;
      }
      if (range.startLineNumber != range.endLineNumber) {
        startsNewStep = true;
      }
      commands.add(ReplaceCommand(range, ''));
    }
    return (shouldPushStackElementBefore: startsNewStep, commands: commands);
  }

  Range _getDeleteRightRange(Selection selection) {
    if (!selection.isEmpty) return selection;

    final position = selection.position;
    final rightOfPosition = MoveOperations(config, model).right(position);

    if (config.trimWhitespaceOnDelete &&
        rightOfPosition.lineNumber != position.lineNumber) {
      // Smart line join (deleting leading whitespace) is on
      // (and) Delete is happening at the end of a line
      final currentLineHasContent =
          model.getLineFirstNonWhitespaceColumn(position.lineNumber) > 0;
      final firstNonWhitespaceColumn = model.getLineFirstNonWhitespaceColumn(
        rightOfPosition.lineNumber,
      );
      if (currentLineHasContent && firstNonWhitespaceColumn > 0) {
        // The next line has content
        return Range(
          position.lineNumber,
          position.column,
          rightOfPosition.lineNumber,
          firstNonWhitespaceColumn,
        );
      }
    }

    return Range.fromPositions(position, rightOfPosition);
  }

  /// [autoClosedCharacters] are the closing characters that the editor has
  /// typed.
  DeleteResult deleteLeft(
    EditOperationType prevEditOperationType,
    List<Selection> selections,
    List<Range> autoClosedCharacters,
  ) {
    if (isAutoClosingPairDelete(
      model,
      selections,
      autoClosingDelete: config.autoClosingDelete,
      autoClosingBrackets: config.autoClosingBrackets,
      autoClosingQuotes: config.autoClosingQuotes,
      autoClosingPairs: config.autoClosingPairs,
      autoClosedCharacters: autoClosedCharacters,
    )) {
      return (
        shouldPushStackElementBefore: true,
        commands: [
          for (final Selection(position: Position(:lineNumber, :column))
              in selections)
            ReplaceCommand(
              Range(lineNumber, column - 1, lineNumber, column + 1),
              '',
            ),
        ],
      );
    }

    return _delete(
      selections,
      _getDeleteLeftRange,
      startsNewStep: prevEditOperationType != .deletingLeft,
    );
  }

  Range _getDeleteLeftRange(Selection selection) {
    if (!selection.isEmpty) return selection;

    final position = selection.position;
    final Position(:lineNumber, :column) = position;

    // Unintend when using tab stops and cursor is within indentation
    if (config.useTabStops && column > 1) {
      final lineContent = model.getLineContent(lineNumber);

      final lastIndentationColumn = switch (strings.firstNonWhitespaceIndex(
        lineContent,
      )) {
        // entire string is whitespace
        -1 => lineContent.length + 1,
        final index => index + 1,
      };

      if (column <= lastIndentationColumn) {
        final toColumn = config.columnFromVisibleColumn(
          model,
          lineNumber,
          cursor_columns.prevIndentTabStop(
            config.visibleColumnFromColumn(model, position),
            config.indentSize,
          ),
        );
        return Range(lineNumber, toColumn, lineNumber, column);
      }
    }

    return Range.fromPositions(_getPositionAfterDeleteLeft(position), position);
  }

  Position _getPositionAfterDeleteLeft(Position position) {
    final Position(:lineNumber, :column) = position;
    if (column > 1) {
      // Convert 1-based columns to 0-based offsets and back.
      final offset = strings.getLeftDeleteOffset(
        column - 1,
        model.getLineContent(lineNumber),
      );
      return Position(lineNumber, offset + 1);
    }
    return lineNumber > 1
        ? Position(lineNumber - 1, model.getLineMaxColumn(lineNumber - 1))
        : position;
  }

  /// Deletes the selections, or the lines of cursors that select nothing, from
  /// the top to the bottom. The commands are in this order too, so that each one has to
  /// know its cursor, also where nothing is deleted.
  EditOperationResult cut(List<Selection> selections) {
    final commands = <ICommand>[];
    Range? lastCutRange;
    // Upstream compares a start with an end. That is no order for selections
    // that overlap, which only stay if the option to merge is off.
    final sorted = [...selections];
    mergeSort(sorted, compare: Range.compareRangesUsingStarts);
    for (final selection in sorted) {
      if (!selection.isEmpty) {
        commands.add(ReplaceCommand(selection, ''));
        continue;
      }
      if (!config.emptySelectionClipboard) {
        // Cannot cut empty selection
        commands.add(SkipCommand(selection));
        continue;
      }

      // This is a full line cut
      final lineNumber = selection.position.lineNumber;
      final Range range;
      if (lineNumber < model.lineCount) {
        // Cutting a line in the middle of the model
        range = Range(lineNumber, 1, lineNumber + 1, 1);
      } else if (lineNumber > 1 && lastCutRange?.endLineNumber != lineNumber) {
        // Cutting the last line & there are more than 1 lines in the model & a
        // previous cut operation does not touch the current cut operation
        range = Range(
          lineNumber - 1,
          model.getLineMaxColumn(lineNumber - 1),
          lineNumber,
          model.getLineMaxColumn(lineNumber),
        );
      } else {
        // Cutting the single line that the model contains
        range = Range(
          lineNumber,
          1,
          lineNumber,
          model.getLineMaxColumn(lineNumber),
        );
      }
      lastCutRange = range;
      commands.add(
        range.isEmpty ? SkipCommand(selection) : ReplaceCommand(range, ''),
      );
    }
    return EditOperationResult(
      .other,
      commands,
      shouldPushStackElementBefore: true,
      shouldPushStackElementAfter: true,
    );
  }
}
