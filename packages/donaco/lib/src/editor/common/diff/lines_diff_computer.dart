import 'range_mapping.dart';

/// Compares two texts by their lines.
abstract interface class ILinesDiffComputer {
  LinesDiff computeDiff(
    List<String> originalLines,
    List<String> modifiedLines,
    LinesDiffComputerOptions options,
  );
}

class const LinesDiffComputerOptions({
  /// Whether whitespace at the ends of a line counts as equal.
  required final bool ignoreTrimWhitespace,

  /// The time after which the result may be an approximation, or null for no
  /// limit.
  ///
  /// Upstream has a number of milliseconds, and 0 for no limit.
  final Duration? maxComputationTime,

  /// Whether to look for lines that were moved.
  required final bool computeMoves,

  /// Whether a change covers whole parts of a word, such as `Diff` in
  /// `linesDiffComputer`.
  final bool extendToSubwords = false,
});

class const LinesDiff(
  final List<DetailedLineRangeMapping> changes,

  /// Sorted by original line ranges.
  /// The original line ranges and the modified line ranges must be disjoint (but
  /// can be touching).
  final List<MovedText> moves, {

  /// Indicates if the time out was reached.
  /// In that case, the diffs might be an approximation and the user should be
  /// asked to rerun the diff with more time.
  required final bool hitTimeout,
});

class const MovedText(
  final LineRangeMapping lineRangeMapping,

  /// The diff from the original text to the moved text.
  /// Must be contained in the original/modified line range.
  /// Can be empty if the text didn't change (only moved).
  final List<DetailedLineRangeMapping> changes,
) {
  MovedText flip() => MovedText(lineRangeMapping.flip(), [
    for (final change in changes) change.flip(),
  ]);
}
