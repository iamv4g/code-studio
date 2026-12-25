import 'dart:typed_data';

import '../../../../base/common/assert.dart';
import '../../core/position.dart';
import '../../core/range.dart';
import '../../core/ranges/line_range.dart';
import '../../core/text/abstract_text.dart';
import '../lines_diff_computer.dart';
import '../package_lines_diff_computer.dart';
import '../range_mapping.dart';
import 'algorithms/diff_algorithm.dart';
import 'algorithms/dynamic_programming_diffing.dart';
import 'algorithms/myers_diff_algorithm.dart';
import 'compute_moved_lines.dart';
import 'heuristic_sequence_optimizations.dart';
import 'line_score.dart';
import 'line_sequence.dart';
import 'lines_slice_char_sequence.dart';
import 'utils.dart';

/// The diff that the setting calls `advanced`.
///
/// When it ignores whitespace, it can also hide a change of whitespace inside of
/// a line. [PackageLinesDiffComputer] does not.
///
/// [createTimeout] is for tests. The others are for [PackageLinesDiffComputer]:
/// it makes the lines of the changes anew, so that they need not be right
/// ([dontAssertLines]), and adds the scores of lines without rounding
/// ([exactScores]).
class const DefaultLinesDiffComputer({
  final ITimeout Function(Duration maxComputationTime) createTimeout =
      DateTimeout.new,
  final bool dontAssertLines = false,
  final bool exactScores = false,
}) implements ILinesDiffComputer {
  @override
  LinesDiff computeDiff(
    List<String> originalLines,
    List<String> modifiedLines,
    LinesDiffComputerOptions options,
  ) => _computeDiff(originalLines, modifiedLines, options, null);

  /// Also returns unweighted character changes, reusing the character diff for
  /// large slices.
  ({LinesDiff diff, List<RangeMapping> rawChanges}) computeDiffWithRawChanges(
    List<String> originalLines,
    List<String> modifiedLines,
    LinesDiffComputerOptions options,
  ) {
    final rawChanges = <RangeMapping>[];
    final diff = _computeDiff(
      originalLines,
      modifiedLines,
      options,
      rawChanges,
    );
    return (diff: diff, rawChanges: rawChanges);
  }

  LinesDiff _computeDiff(
    List<String> originalLines,
    List<String> modifiedLines,
    LinesDiffComputerOptions options,
    List<RangeMapping>? rawChanges,
  ) {
    switch ((originalLines, modifiedLines)) {
      case ([], []):
      case ([final original], [final modified]) when original == modified:
        return const LinesDiff([], [], hitTimeout: false);
    }

    if ((originalLines, modifiedLines) case ([''], _) || (_, [''])) {
      return _everything(originalLines, modifiedLines, rawChanges);
    }

    return _Computation(
      originalLines,
      modifiedLines,
      options,
      switch (options.maxComputationTime) {
        null => const InfiniteTimeout(),
        final time => createTimeout(time),
      },
      rawChanges,
    ).compute(dontAssertLines: dontAssertLines, exactScores: exactScores);
  }
}

/// The diff when one of the texts is empty.
LinesDiff _everything(
  List<String> originalLines,
  List<String> modifiedLines,
  List<RangeMapping>? rawChanges,
) {
  Range all(List<String> lines) =>
      Range(1, 1, lines.length, lines.last.length + 1);
  final mapping = RangeMapping(all(originalLines), all(modifiedLines));
  rawChanges?.add(mapping);
  return LinesDiff(
    [
      DetailedLineRangeMapping(
        LineRange(1, originalLines.length + 1),
        LineRange(1, modifiedLines.length + 1),
        [mapping],
      ),
    ],
    const [],
    hitTimeout: false,
  );
}

/// One call of [DefaultLinesDiffComputer].
class _Computation(
  final List<String> _originalLines,
  final List<String> _modifiedLines,
  final LinesDiffComputerOptions _options,
  final ITimeout _timeout,

  /// Gets the changes of characters before they are made readable.
  final List<RangeMapping>? _rawChanges,
) {
  late bool _hitTimeout;

  LinesDiff compute({
    required bool dontAssertLines,
    required bool exactScores,
  }) {
    final perfectHashes = <String, int>{};
    Int32List hash(List<String> lines) {
      final result = Int32List(lines.length);
      for (var i = 0; i < result.length; i++) {
        result[i] = perfectHashes.putIfAbsent(
          trimLine(lines[i]),
          () => perfectHashes.length,
        );
      }
      return result;
    }

    final originalHashes = hash(_originalLines);
    final modifiedHashes = hash(_modifiedLines);
    final alignments = _alignLines(
      LineSequence(originalHashes, _originalLines),
      LineSequence(modifiedHashes, _modifiedLines),
      exactScores: exactScores,
    );

    final mappings = <RangeMapping>[];
    var originalEnd = 0;
    var modifiedEnd = 0;

    void scanForWhitespaceChanges(int equalLinesCount) {
      if (_options.ignoreTrimWhitespace) {
        return;
      }
      for (var i = 0; i < equalLinesCount; i++) {
        final original = originalEnd + i;
        final modified = modifiedEnd + i;
        if (_originalLines[original] != _modifiedLines[modified]) {
          // This is because of whitespace changes, diff these lines
          mappings.addAll(
            _refineDiff(
              LineRange.ofLength(original + 1, 1),
              LineRange.ofLength(modified + 1, 1),
              _rawChanges,
            ),
          );
        }
      }
    }

    for (final SequenceDiff(:seq1Range, :seq2Range) in alignments) {
      assertFn(
        () => seq1Range.start - originalEnd == seq2Range.start - modifiedEnd,
      );
      scanForWhitespaceChanges(seq1Range.start - originalEnd);
      originalEnd = seq1Range.endExclusive;
      modifiedEnd = seq2Range.endExclusive;
      mappings.addAll(
        _refineDiff(
          LineRange(seq1Range.start + 1, originalEnd + 1),
          LineRange(seq2Range.start + 1, modifiedEnd + 1),
          _rawChanges,
        ),
      );
    }
    scanForWhitespaceChanges(_originalLines.length - originalEnd);

    final changes = lineRangeMappingsFromRangeMappings(
      mappings,
      ArrayText(_originalLines),
      ArrayText(_modifiedLines),
      dontAssertStartLine: dontAssertLines,
    );
    final moves = _options.computeMoves
        ? _computeMoves(changes, originalHashes, modifiedHashes)
        : const <MovedText>[];

    assertFn(
      () => changes.every(
        (change) => isInTexts(change, _originalLines, _modifiedLines),
      ),
    );
    return LinesDiff(changes, moves, hitTimeout: _hitTimeout);
  }

  List<SequenceDiff> _alignLines(
    LineSequence sequence1,
    LineSequence sequence2, {
    required bool exactScores,
  }) {
    final DiffAlgorithmResult result;
    if (_originalLines.length + _modifiedLines.length < 1700) {
      // Use the improved algorithm for small files
      result = exactScores
          ? computeExactDynamicProgrammingDiff(
              sequence1,
              sequence2,
              unit: kExactScoreUnit,
              equalityScore: _scoring(
                exactLineScore,
                kExactScoreUnit ~/ 100 * 99,
              ),
              timeout: _timeout,
            )
          : computeDynamicProgrammingDiff(
              sequence1,
              sequence2,
              equalityScore: _scoring(lineScore, 0.99),
              timeout: _timeout,
            );
    } else {
      result = computeMyersDiff(sequence1, sequence2, timeout: _timeout);
    }
    _hitTimeout = result.hitTimeout;
    return removeVeryShortMatchingLinesBetweenDiffs(
      sequence1,
      optimizeSequenceDiffs(sequence1, sequence2, result.diffs),
    );
  }

  /// The score of two lines that are the same without whitespace: [ofLength] when
  /// they are equal, and [ofOthers] when they are not.
  double Function(int offset1, int offset2) _scoring(
    num Function(int length) ofLength,
    num ofOthers,
  ) {
    final others = ofOthers.toDouble();
    final scores = Float64List(_modifiedLines.length);
    for (final (i, line) in _modifiedLines.indexed) {
      scores[i] = ofLength(line.length).toDouble();
    }
    return (offset1, offset2) =>
        _originalLines[offset1] == _modifiedLines[offset2]
        ? scores[offset2]
        : others;
  }

  List<MovedText> _computeMoves(
    List<DetailedLineRangeMapping> changes,
    Int32List originalHashes,
    Int32List modifiedHashes,
  ) {
    final moves = computeMovedLines(
      changes,
      _originalLines,
      _modifiedLines,
      originalHashes,
      modifiedHashes,
      _timeout,
    );
    // The search gives what it has when the time is over.
    _hitTimeout |= !_timeout.isValid;
    return [
      for (final move in moves)
        MovedText(
          move,
          lineRangeMappingsFromRangeMappings(
            _refineDiff(move.original, move.modified, null),
            ArrayText(_originalLines),
            ArrayText(_modifiedLines),
            dontAssertStartLine: true,
          ),
        ),
    ];
  }

  /// The changes of characters in the lines of [original] and [modified].
  List<RangeMapping> _refineDiff(
    LineRange original,
    LineRange modified,
    List<RangeMapping>? rawChanges,
  ) {
    final range = LineRangeMapping(
      original,
      modified,
    ).toValidRangeMapping(_originalLines, _modifiedLines);
    final slice1 = LinesSliceCharSequence(
      _originalLines,
      range.originalRange,
      considerWhitespaceChanges: !_options.ignoreTrimWhitespace,
    );
    final slice2 = LinesSliceCharSequence(
      _modifiedLines,
      range.modifiedRange,
      considerWhitespaceChanges: !_options.ignoreTrimWhitespace,
    );
    RangeMapping toRanges(SequenceDiff diff) => RangeMapping(
      slice1.translateRange(diff.seq1Range),
      slice2.translateRange(diff.seq2Range),
    );

    // The algorithms would ask only after they have made their tables, which
    // takes longer than the rest when there are many small changes.
    if (!_timeout.isValid) {
      _hitTimeout = true;
      final everything = toRanges(
        DiffAlgorithmResult.trivial(slice1, slice2).diffs.single,
      );
      rawChanges?.add(everything);
      return [everything];
    }

    final useDynamicProgramming =
        slice1.elements.length + slice2.elements.length < 500;
    final result = useDynamicProgramming
        ? computeDynamicProgrammingDiff(slice1, slice2, timeout: _timeout)
        : computeMyersDiff(slice1, slice2, timeout: _timeout);
    _hitTimeout |= result.hitTimeout;

    if (rawChanges != null) {
      // The small-slice display algorithm favors consecutive matches over the
      // longest common subsequence.
      final rawResult = useDynamicProgramming
          ? computeMyersDiff(slice1, slice2, timeout: _timeout)
          : result;
      _hitTimeout |= rawResult.hitTimeout;
      rawChanges.addAll(rawResult.diffs.map(toRanges));
    }

    var diffs = optimizeSequenceDiffs(slice1, slice2, result.diffs);
    diffs = extendDiffsToEntireWordIfAppropriate(
      slice1,
      slice2,
      diffs,
      (sequence, offset) => sequence.findWordContaining(offset),
      timeout: _timeout,
    );
    if (_options.extendToSubwords) {
      diffs = extendDiffsToEntireWordIfAppropriate(
        slice1,
        slice2,
        diffs,
        (sequence, offset) => sequence.findSubWordContaining(offset),
        force: true,
        timeout: _timeout,
      );
    }
    diffs = removeShortMatches(diffs);
    diffs = removeVeryShortMatchingTextBetweenLongDiffs(
      slice1,
      slice2,
      diffs,
      timeout: _timeout,
    );
    // The steps above stop when the time is over.
    _hitTimeout |= !_timeout.isValid;
    return [for (final diff in diffs) toRanges(diff)];
  }
}

/// Whether all positions of [change] exist in the two texts.
bool isInTexts(
  DetailedLineRangeMapping change,
  List<String> originalLines,
  List<String> modifiedLines,
) {
  bool isPosition(Position position, List<String> lines) =>
      position.lineNumber >= 1 &&
      position.lineNumber <= lines.length &&
      position.column >= 1 &&
      position.column <= lines[position.lineNumber - 1].length + 1;
  bool isRange(Range range, List<String> lines) =>
      isPosition(range.startPosition, lines) &&
      isPosition(range.endPosition, lines);
  // A LineRange never ends before its start.
  bool areLines(LineRange range, List<String> lines) =>
      range.startLineNumber >= 1 &&
      range.endLineNumberExclusive <= lines.length + 1;

  return change.innerChanges!.every(
        (c) =>
            isRange(c.originalRange, originalLines) &&
            isRange(c.modifiedRange, modifiedLines),
      ) &&
      areLines(change.original, originalLines) &&
      areLines(change.modified, modifiedLines);
}
