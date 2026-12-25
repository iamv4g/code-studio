import '../core/position.dart';
import '../core/range.dart';
import '../core/ranges/line_range.dart';
import '../core/text/abstract_text.dart';
import 'default_lines_diff_computer/algorithms/diff_algorithm.dart';
import 'default_lines_diff_computer/default_lines_diff_computer.dart';
import 'default_lines_diff_computer/utils.dart';
import 'lines_diff_computer.dart';
import 'range_mapping.dart';

/// The diff that the editor shows, with the results of the package
/// `@vscode/diff`. The setting calls it `advanced-wasm`.
///
/// It is the diff of [DefaultLinesDiffComputer], but it always compares the
/// whitespace. To ignore it only hides the changes at the ends of a line.
///
/// [createTimeout] is for tests.
class const PackageLinesDiffComputer({
  final ITimeout Function(Duration maxComputationTime) createTimeout =
      DateTimeout.new,
}) implements ILinesDiffComputer {
  @override
  LinesDiff computeDiff(
    List<String> originalLines,
    List<String> modifiedLines,
    LinesDiffComputerOptions options,
  ) {
    final diff =
        DefaultLinesDiffComputer(
          createTimeout: createTimeout,
          dontAssertLines: true,
          exactScores: true,
        ).computeDiff(
          originalLines,
          modifiedLines,
          LinesDiffComputerOptions(
            ignoreTrimWhitespace: false,
            maxComputationTime: options.maxComputationTime,
            computeMoves: options.computeMoves,
            extendToSubwords: options.extendToSubwords,
          ),
        );
    final original = ArrayText(originalLines);
    final modified = ArrayText(modifiedLines);
    return LinesDiff(
      lineRangeMappingsFromRangeMappings(
        [
          for (final change in diff.changes)
            for (final mapping in change.innerChanges!)
              if (!options.ignoreTrimWhitespace ||
                  !_isAtEnds(mapping.originalRange, originalLines) ||
                  !_isAtEnds(mapping.modifiedRange, modifiedLines))
                mapping,
        ],
        original,
        modified,
      ),
      [
        for (final move in diff.moves)
          _adaptMove(move, originalLines, modifiedLines, original, modified),
      ],
      hitTimeout: diff.hitTimeout,
    );
  }
}

/// Whether [range] has only whitespace before or after the other characters of
/// one line.
bool _isAtEnds(Range range, List<String> lines) {
  if (!range.isSingleLine) {
    return false;
  }
  final line = lines[range.startLineNumber - 1];
  bool isWhitespace(int start, int end) {
    for (var i = start; i < end; i++) {
      if (!isTrimmed(line.codeUnitAt(i))) {
        return false;
      }
    }
    return true;
  }

  final start = range.startColumn - 1;
  final end = range.endColumn - 1;
  return isWhitespace(start, end) &&
      (isWhitespace(0, start) || isWhitespace(end, line.length));
}

/// The package describes a move by the characters from the start of its first
/// line to the start of the line after it. That shows at the end of a text.
MovedText _adaptMove(
  MovedText move,
  List<String> originalLines,
  List<String> modifiedLines,
  AbstractText originalText,
  AbstractText modifiedText,
) {
  final LineRangeMapping(:original, :modified) = move.lineRangeMapping;
  final originalAtEnd = original.endLineNumberExclusive > originalLines.length;
  final modifiedAtEnd = modified.endLineNumberExclusive > modifiedLines.length;
  if (!originalAtEnd && !modifiedAtEnd) {
    return move;
  }

  // An empty line at the end has no characters, and so does not belong to it.
  LineRange lines(LineRange range, List<String> lines) =>
      range.endLineNumberExclusive > lines.length && lines.last.isEmpty
      ? range.deltaLength(-1)
      : range;
  final mapping = LineRangeMapping(
    lines(original, originalLines),
    lines(modified, modifiedLines),
  );
  if (originalAtEnd && modifiedAtEnd) {
    return MovedText(mapping, move.changes);
  }

  // Only one of the texts has a line break after the last line of the move.
  Position end(LineRange range, List<String> lines) => Position(
    range.endLineNumberExclusive - 1,
    lines[range.endLineNumberExclusive - 2].length + 1,
  );
  Range lineBreak(LineRange range, List<String> lines, {required bool atEnd}) =>
      Range.fromPositions(
        end(range, lines),
        atEnd ? end(range, lines) : Position(range.endLineNumberExclusive, 1),
      );
  final mappings = [for (final change in move.changes) ...change.innerChanges!];
  var last = RangeMapping(
    lineBreak(original, originalLines, atEnd: originalAtEnd),
    lineBreak(modified, modifiedLines, atEnd: modifiedAtEnd),
  );
  if (mappings.lastOrNull case final previous?
      when previous.originalRange.endPosition ==
          last.originalRange.startPosition) {
    mappings.removeLast();
    last = RangeMapping(
      previous.originalRange.plusRange(last.originalRange),
      previous.modifiedRange.plusRange(last.modifiedRange),
    );
  }
  // The line break can be the one that the change before it has added.
  if (originalText.getValueOfRange(last.originalRange) !=
      modifiedText.getValueOfRange(last.modifiedRange)) {
    mappings.add(last);
  }
  return MovedText(
    mapping,
    lineRangeMappingsFromRangeMappings(
      mappings,
      originalText,
      modifiedText,
      dontAssertStartLine: true,
    ),
  );
}
