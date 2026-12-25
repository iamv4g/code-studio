import 'package:collection/collection.dart';

import '../../../base/common/assert.dart';
import '../../../base/common/errors.dart';
import '../../../base/common/js_number.dart';
import '../core/edits/text_edit.dart';
import '../core/position.dart';
import '../core/range.dart';
import '../core/ranges/line_range.dart';
import '../core/text/abstract_text.dart';

/// Maps a line range in the original text model to a line range in the modified
/// text model.
class const LineRangeMapping(
  /// The line range in the original text model.
  final LineRange original,

  /// The line range in the modified text model.
  final LineRange modified,
) {
  /// The lines between the [mappings], and those before and after them.
  static List<LineRangeMapping> inverse(
    List<LineRangeMapping> mappings, {
    required int originalLineCount,
    required int modifiedLineCount,
  }) {
    final result = <LineRangeMapping>[];
    var lastOriginalEndLineNumber = 1;
    var lastModifiedEndLineNumber = 1;

    void addUntil(int originalLineNumber, int modifiedLineNumber) {
      final mapping = LineRangeMapping(
        LineRange(lastOriginalEndLineNumber, originalLineNumber),
        LineRange(lastModifiedEndLineNumber, modifiedLineNumber),
      );
      if (!mapping.modified.isEmpty) {
        result.add(mapping);
      }
    }

    for (final m in mappings) {
      addUntil(m.original.startLineNumber, m.modified.startLineNumber);
      lastOriginalEndLineNumber = m.original.endLineNumberExclusive;
      lastModifiedEndLineNumber = m.modified.endLineNumberExclusive;
    }
    addUntil(originalLineCount + 1, modifiedLineCount + 1);
    return result;
  }

  /// The parts of the [mappings] inside of both ranges.
  static List<LineRangeMapping> clip(
    List<LineRangeMapping> mappings,
    LineRange originalRange,
    LineRange modifiedRange,
  ) => [
    for (final m in mappings)
      if ((
            m.original.intersect(originalRange),
            m.modified.intersect(modifiedRange),
          )
          case (
            final original? && LineRange(isEmpty: false),
            final modified? && LineRange(isEmpty: false),
          ))
        LineRangeMapping(original, modified),
  ];

  /// Creates the mapping that [toChange] turned into [change].
  factory fromChange(ChangedLines change) {
    // Without an end the change has no lines on that side, and the start is the
    // line before it.
    LineRange range(int start, int end) =>
        end == 0 ? LineRange(start + 1, start + 1) : LineRange(start, end + 1);

    return LineRangeMapping(
      range(change.originalStartLineNumber, change.originalEndLineNumber),
      range(change.modifiedStartLineNumber, change.modifiedEndLineNumber),
    );
  }

  /// The inverse of [LineRangeMapping.fromChange].
  ChangedLines toChange() {
    (int, int) ends(LineRange range) => range.isEmpty
        ? (range.startLineNumber - 1, 0)
        : (range.startLineNumber, range.endLineNumberExclusive - 1);

    final (originalStart, originalEnd) = ends(original);
    final (modifiedStart, modifiedEnd) = ends(modified);
    return ChangedLines(
      originalStartLineNumber: originalStart,
      originalEndLineNumber: originalEnd,
      modifiedStartLineNumber: modifiedStart,
      modifiedEndLineNumber: modifiedEnd,
    );
  }

  @override
  String toString() => '{$original->$modified}';

  LineRangeMapping flip() => LineRangeMapping(modified, original);

  LineRangeMapping join(LineRangeMapping other) => LineRangeMapping(
    original.join(other.original),
    modified.join(other.modified),
  );

  /// This method assumes that the mapping describes a valid diff!
  /// I.e. if one range is empty, the other range cannot be the entire document.
  /// It avoids various problems when the line range points to non-existing
  /// line-numbers.
  RangeMapping toRangeMapping() {
    if ((original.toInclusiveRange(), modified.toInclusiveRange()) case (
      final original?,
      final modified?,
    )) {
      return RangeMapping(original, modified);
    }
    if (original.startLineNumber == 1 || modified.startLineNumber == 1) {
      if (original.startLineNumber != modified.startLineNumber) {
        // If one line range starts at 1, the other one must start at 1 as well.
        throw BugIndicatingError('not a valid diff');
      }

      // Because one range is empty and both ranges start at line 1, none of the
      // ranges can cover all lines. Thus, `endLineNumberExclusive` is a valid
      // line number.
      return RangeMapping(
        original.toExclusiveRange(),
        modified.toExclusiveRange(),
      );
    }

    // We can assume here that both startLineNumbers are greater than 1.
    Range fromEndOfLineBefore(LineRange range) => Range(
      range.startLineNumber - 1,
      kMaxSafeInteger,
      range.endLineNumberExclusive - 1,
      kMaxSafeInteger,
    );
    return RangeMapping(
      fromEndOfLineBefore(original),
      fromEndOfLineBefore(modified),
    );
  }

  /// Like [toRangeMapping], but every position is one of the texts, so that the
  /// result does not end in a column after the end of a line.
  ///
  /// This method assumes that the mapping describes a valid diff!
  /// I.e. if one range is empty, the other range cannot be the entire document.
  RangeMapping toValidRangeMapping(
    List<String> originalLines,
    List<String> modifiedLines,
  ) {
    if (original.endLineNumberExclusive <= originalLines.length &&
        modified.endLineNumberExclusive <= modifiedLines.length) {
      return RangeMapping(
        original.toExclusiveRange(),
        modified.toExclusiveRange(),
      );
    }

    Position endOfLine(int lineNumber, List<String> lines) =>
        Position(lineNumber, lines[lineNumber - 1].length + 1);

    if (!original.isEmpty && !modified.isEmpty) {
      Range toEndOfLastLine(LineRange range, List<String> lines) =>
          Range.fromPositions(
            Position(range.startLineNumber, 1),
            endOfLine(range.endLineNumberExclusive - 1, lines),
          );
      return RangeMapping(
        toEndOfLastLine(original, originalLines),
        toEndOfLastLine(modified, modifiedLines),
      );
    }

    if (original.startLineNumber > 1 && modified.startLineNumber > 1) {
      Range fromEndOfLineBefore(LineRange range, List<String> lines) =>
          Range.fromPositions(
            endOfLine(range.startLineNumber - 1, lines),
            endOfLine(range.endLineNumberExclusive - 1, lines),
          );
      return RangeMapping(
        fromEndOfLineBefore(original, originalLines),
        fromEndOfLineBefore(modified, modifiedLines),
      );
    }

    // One range is empty, one touches the last line and one starts at line 1,
    // so that one range is the entire document.
    throw BugIndicatingError();
  }
}

/// Maps a line range in the original text model to a line range in the modified
/// text model.
/// Also contains inner range mappings.
class const DetailedLineRangeMapping(
  super.original,
  super.modified,

  /// If inner changes have not been computed, this is set to null.
  /// Otherwise, it represents the character-level diff in this line range.
  /// The original range of each range mapping should be contained in the original
  /// line range (same for modified), exceptions are new-lines.
  /// Must not be an empty list.
  final List<RangeMapping>? innerChanges,
) extends LineRangeMapping {
  /// The edit that makes the [innerChanges] of all [mappings].
  static TextEdit toTextEdit(
    List<DetailedLineRangeMapping> mappings,
    AbstractText modified,
  ) => TextEdit([
    for (final m in mappings)
      for (final change in m.innerChanges ?? const <RangeMapping>[])
        change.toTextEdit(modified),
  ]);

  new fromRangeMappings(List<RangeMapping> rangeMappings)
    : this(
        LineRange.joinAll([
          for (final r in rangeMappings)
            LineRange.fromRangeInclusive(r.originalRange),
        ]),
        LineRange.joinAll([
          for (final r in rangeMappings)
            LineRange.fromRangeInclusive(r.modifiedRange),
        ]),
        rangeMappings,
      );

  @override
  DetailedLineRangeMapping flip() => DetailedLineRangeMapping(
    modified,
    original,
    innerChanges?.map((c) => c.flip()).toList(),
  );

  DetailedLineRangeMapping withInnerChangesFromLineRanges() =>
      DetailedLineRangeMapping(original, modified, [toRangeMapping()]);
}

/// Maps a range in the original text model to a range in the modified text
/// model.
class const RangeMapping(
  /// The original range.
  final Range originalRange,

  /// The modified range.
  final Range modifiedRange,
) {
  static void assertSorted(List<RangeMapping> rangeMappings) {
    if (!checkAdjacentItems(
      rangeMappings,
      (previous, current) =>
          previous.originalRange.endPosition.isBeforeOrEqual(
            current.originalRange.startPosition,
          ) &&
          previous.modifiedRange.endPosition.isBeforeOrEqual(
            current.modifiedRange.startPosition,
          ),
    )) {
      throw BugIndicatingError('Range mappings must be sorted');
    }
  }

  @override
  String toString() => '{$originalRange->$modifiedRange}';

  RangeMapping flip() => RangeMapping(modifiedRange, originalRange);

  /// Creates a single text edit that describes the change from the original to
  /// the modified text.
  TextReplacement toTextEdit(AbstractText modified) =>
      TextReplacement(originalRange, modified.getValueOfRange(modifiedRange));

  /// The lines that this mapping changes, with the mapping as the only inner
  /// change.
  ///
  /// It describes the edit that replaces [originalRange] with the text of
  /// [modifiedRange].
  DetailedLineRangeMapping toLineRangeMapping(
    AbstractText originalLines,
    AbstractText modifiedLines,
  ) {
    var lineStartDelta = 0;
    var lineEndDelta = 0;

    // original: ]xxx \n <- this line is not modified
    // modified: ]xx  \n
    if (modifiedRange.endColumn == 1 && originalRange.endColumn == 1) {
      lineEndDelta = -1;
    }

    // original: xxx[ \n <- this line is not modified
    // modified: xxx[ \n
    if (modifiedRange.startColumn - 1 >=
            modifiedLines.getLineLength(modifiedRange.startLineNumber) &&
        originalRange.startColumn - 1 >=
            originalLines.getLineLength(originalRange.startLineNumber) &&
        originalRange.startLineNumber <=
            originalRange.endLineNumber + lineEndDelta &&
        modifiedRange.startLineNumber <=
            modifiedRange.endLineNumber + lineEndDelta) {
      // We can only do this if the range is not empty yet
      lineStartDelta = 1;
    }

    LineRange lines(Range range) => LineRange(
      range.startLineNumber + lineStartDelta,
      range.endLineNumber + 1 + lineEndDelta,
    );
    return DetailedLineRangeMapping(
      lines(originalRange),
      lines(modifiedRange),
      [this],
    );
  }
}

/// Joins the [alignments] that share a line or touch, and gives the lines of
/// each group.
///
/// [dontAssertStartLine] is for the diff of a part of the text, whose first
/// lines need not have the same number.
List<DetailedLineRangeMapping> lineRangeMappingsFromRangeMappings(
  List<RangeMapping> alignments,
  AbstractText originalLines,
  AbstractText modifiedLines, {
  bool dontAssertStartLine = false,
}) {
  final changes = [
    for (final group
        in alignments
            .map((a) => a.toLineRangeMapping(originalLines, modifiedLines))
            .splitBetween(
              (a1, a2) =>
                  !a1.original.intersectsOrTouches(a2.original) &&
                  !a1.modified.intersectsOrTouches(a2.modified),
            ))
      DetailedLineRangeMapping(
        group.first.original.join(group.last.original),
        group.first.modified.join(group.last.modified),
        [for (final mapping in group) ...mapping.innerChanges!],
      ),
  ];

  assertFn(() {
    if (!dontAssertStartLine && changes.isNotEmpty) {
      if (changes.first.modified.startLineNumber !=
          changes.first.original.startLineNumber) {
        return false;
      }

      if (modifiedLines.length.lineCount -
              changes.last.modified.endLineNumberExclusive !=
          originalLines.length.lineCount -
              changes.last.original.endLineNumberExclusive) {
        return false;
      }
    }
    return checkAdjacentItems(
      changes,
      (m1, m2) =>
          m2.original.startLineNumber - m1.original.endLineNumberExclusive ==
              m2.modified.startLineNumber -
                  m1.modified.endLineNumberExclusive &&
          // There has to be an unchanged line in between (otherwise both diffs
          // should have been joined)
          m1.original.endLineNumberExclusive < m2.original.startLineNumber,
    );
  });

  return changes;
}

/// The lines of a change as the old diff gives them.
///
/// The ends belong to the change. A side without lines has the end 0, and its
/// start is the line before the change.
class const ChangedLines({
  required final int originalStartLineNumber,
  required final int originalEndLineNumber,
  required final int modifiedStartLineNumber,
  required final int modifiedEndLineNumber,
});
