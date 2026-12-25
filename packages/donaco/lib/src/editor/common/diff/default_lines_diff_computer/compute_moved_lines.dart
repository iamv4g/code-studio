import 'dart:math' as math;
import 'dart:typed_data';

import 'package:collection/collection.dart';

import '../../../../base/common/arrays_find.dart';
import '../../core/range.dart';
import '../../core/ranges/line_range.dart';
import '../range_mapping.dart';
import 'algorithms/diff_algorithm.dart';
import 'algorithms/myers_diff_algorithm.dart';
import 'lines_slice_char_sequence.dart';
import 'utils.dart';

/// The lines that [changes] delete at one place and insert at another.
///
/// Two lines are equal when they have the same number in [originalHashes] and
/// [modifiedHashes].
List<LineRangeMapping> computeMovedLines(
  List<DetailedLineRangeMapping> changes,
  List<String> originalLines,
  List<String> modifiedLines,
  Int32List originalHashes,
  Int32List modifiedHashes,
  ITimeout timeout,
) {
  final (
    :moves,
    :excludedChanges,
  ) = _computeMovesFromSimpleDeletionsToSimpleInsertions(
    changes,
    originalLines,
    modifiedLines,
    timeout,
  );
  if (!timeout.isValid) {
    return [];
  }

  moves.addAll(
    _computeUnchangedMoves(
      [
        for (final change in changes)
          if (!excludedChanges.contains(change)) change,
      ],
      originalLines,
      modifiedLines,
      originalHashes,
      modifiedHashes,
      timeout,
    ),
  );

  // Ignore too short moves
  bool isLongEnough(LineRangeMapping move) {
    final lengths = [
      for (final line in move.original.toOffsetRange().slice(originalLines))
        trimLine(line).length,
    ];
    return lengths.sum + lengths.length - 1 >= 15 &&
        lengths.where((length) => length >= 2).length >= 2;
  }

  return _removeMovesInSameDiff(
    changes,
    _joinCloseConsecutiveMoves(moves).where(isLongEnough),
  );
}

({List<LineRangeMapping> moves, Set<DetailedLineRangeMapping> excludedChanges})
_computeMovesFromSimpleDeletionsToSimpleInsertions(
  List<DetailedLineRangeMapping> changes,
  List<String> originalLines,
  List<String> modifiedLines,
  ITimeout timeout,
) {
  final deletions = [
    for (final c in changes)
      if (c.modified.isEmpty && c.original.length >= 3)
        LineRangeFragment(c.original, originalLines, c),
  ];
  final insertions = [
    for (final c in changes)
      if (c.original.isEmpty && c.modified.length >= 3)
        LineRangeFragment(c.modified, modifiedLines, c),
  ];

  final moves = <LineRangeMapping>[];
  final excludedChanges = Set<DetailedLineRangeMapping>.identity();
  for (final deletion in deletions) {
    var highestSimilarity = -1.0;
    LineRangeFragment? best;
    for (final insertion in insertions) {
      final similarity = deletion.computeSimilarity(insertion);
      if (similarity > highestSimilarity) {
        highestSimilarity = similarity;
        best = insertion;
      }
    }

    if (best != null && highestSimilarity > 0.90) {
      insertions.remove(best);
      moves.add(LineRangeMapping(deletion.range, best.range));
      excludedChanges
        ..add(deletion.source)
        ..add(best.source);
    }

    if (!timeout.isValid) {
      break;
    }
  }
  return (moves: moves, excludedChanges: excludedChanges);
}

/// Lines of the original text that also are in the modified text.
class _PossibleMapping(
  final int originalStart,
  final int modifiedStart,
  var int length,
);

List<LineRangeMapping> _computeUnchangedMoves(
  List<DetailedLineRangeMapping> changes,
  List<String> originalLines,
  List<String> modifiedLines,
  Int32List originalHashes,
  Int32List modifiedHashes,
  ITimeout timeout,
) {
  (int, int, int) keyAt(Int32List hashes, int lineNumber) =>
      (hashes[lineNumber - 1], hashes[lineNumber], hashes[lineNumber + 1]);

  // Where three lines start that are deleted.
  final originalStarts = <(int, int, int), List<int>>{};
  for (final change in changes) {
    final end = change.original.endLineNumberExclusive - 2;
    for (var i = change.original.startLineNumber; i < end; i++) {
      (originalStarts[keyAt(originalHashes, i)] ??= []).add(i);
    }
  }

  final possibleMappings = <_PossibleMapping>[];
  for (final change in changes) {
    // Those that go on up to the line before, by the original line at which the
    // next three lines have to start.
    var lastMappings = <int, _PossibleMapping>{};
    final end = change.modified.endLineNumberExclusive - 2;
    for (var i = change.modified.startLineNumber; i < end; i++) {
      final nextMappings = <int, _PossibleMapping>{};
      for (final start
          in originalStarts[keyAt(modifiedHashes, i)] ?? const <int>[]) {
        var mapping = lastMappings[start];
        if (mapping == null) {
          mapping = _PossibleMapping(start, i, 3);
          possibleMappings.add(mapping);
        } else {
          mapping.length++;
        }
        nextMappings[start + 1] = mapping;
      }
      lastMappings = nextMappings;
      if (!timeout.isValid) {
        return [];
      }
    }
  }

  // The longest first. Those of one length keep their order.
  mergeSort(possibleMappings, compare: (a, b) => b.length - a.length);

  final moves = <LineRangeMapping>[];
  final modifiedSet = LineRangeSet();
  final originalSet = LineRangeSet();
  for (final mapping in possibleMappings) {
    if (!timeout.isValid) {
      break;
    }
    final delta = mapping.modifiedStart - mapping.originalStart;
    final modifiedSections = modifiedSet.subtractFrom(
      LineRange.ofLength(mapping.modifiedStart, mapping.length),
    );
    final originalTranslatedSections = originalSet
        .subtractFrom(LineRange.ofLength(mapping.originalStart, mapping.length))
        .getWithDelta(delta);

    for (final modified
        in modifiedSections
            .getIntersection(originalTranslatedSections)
            .ranges) {
      if (modified.length < 3) {
        continue;
      }
      final original = modified.delta(-delta);
      moves.add(LineRangeMapping(original, modified));
      modifiedSet.addRange(modified);
      originalSet.addRange(original);
    }
  }

  // No two of them start at the same line.
  moves.sort(_compareByOriginal);

  /// How many more lines after [original] and [modified], or before them with
  /// the [direction] -1, belong to a move. At most [max].
  int extend(int original, int modified, int direction, int max) {
    var count = 0;
    while (count < max) {
      final originalLine = original + count * direction;
      final modifiedLine = modified + count * direction;
      if (originalLine < 1 ||
          modifiedLine < 1 ||
          originalLine > originalLines.length ||
          modifiedLine > modifiedLines.length ||
          modifiedSet.contains(modifiedLine) ||
          originalSet.contains(originalLine) ||
          !_areLinesSimilar(
            originalLines[originalLine - 1],
            modifiedLines[modifiedLine - 1],
            timeout,
          )) {
        break;
      }
      count++;
    }
    return count;
  }

  for (final (i, LineRangeMapping(:original, :modified)) in moves.indexed) {
    if (!timeout.isValid) {
      break;
    }
    final firstOriginal = findLastMonotonous(
      changes,
      (c) => c.original.startLineNumber <= original.startLineNumber,
    )!;
    final firstModified = findLastMonotonous(
      changes,
      (c) => c.modified.startLineNumber <= modified.startLineNumber,
    )!;
    final linesAbove = math.max(
      original.startLineNumber - firstOriginal.original.startLineNumber,
      modified.startLineNumber - firstModified.modified.startLineNumber,
    );

    final lastOriginal = findLastMonotonous(
      changes,
      (c) => c.original.startLineNumber < original.endLineNumberExclusive,
    )!;
    final lastModified = findLastMonotonous(
      changes,
      (c) => c.modified.startLineNumber < modified.endLineNumberExclusive,
    )!;
    final linesBelow = math.max(
      lastOriginal.original.endLineNumberExclusive -
          original.endLineNumberExclusive,
      lastModified.modified.endLineNumberExclusive -
          modified.endLineNumberExclusive,
    );

    final above = extend(
      original.startLineNumber - 1,
      modified.startLineNumber - 1,
      -1,
      linesAbove,
    );
    LineRange linesBefore(LineRange range) =>
        LineRange(range.startLineNumber - above, range.startLineNumber);
    // In the original text no later move comes here: this one is between them.
    modifiedSet.addRange(linesBefore(modified));

    final below = extend(
      original.endLineNumberExclusive,
      modified.endLineNumberExclusive,
      1,
      linesBelow,
    );
    LineRange linesAfter(LineRange range) =>
        LineRange.ofLength(range.endLineNumberExclusive, below);
    originalSet.addRange(linesAfter(original));
    modifiedSet.addRange(linesAfter(modified));

    moves[i] = LineRangeMapping(
      original.addMargin(above, below),
      modified.addMargin(above, below),
    );
  }
  return moves;
}

int _compareByOriginal(LineRangeMapping a, LineRangeMapping b) =>
    a.original.startLineNumber - b.original.startLineNumber;

/// Whether more than 60% of the characters are the same in both lines.
///
/// As upstream, it leaves out the last character of each line, reads the places
/// of the trimmed line in the entire one, and counts the characters of a longer
/// [line2] only up to the length of [line1].
bool _areLinesSimilar(String line1, String line2, ITimeout timeout) {
  if (trimLine(line1) == trimLine(line2)) {
    return true;
  }
  if (line1.length > 300 && line2.length > 300) {
    return false;
  }

  LinesSliceCharSequence characters(String line) => LinesSliceCharSequence(
    [line],
    Range(1, 1, 1, line.length),
    considerWhitespaceChanges: false,
  );
  final result = computeMyersDiff(
    characters(line1),
    characters(line2),
    timeout: timeout,
  );

  int countNonSpace(String line, int start, int end) {
    var count = 0;
    for (var i = start; i < end; i++) {
      if (!isSpace(line.codeUnitAt(i))) {
        count++;
      }
    }
    return count;
  }

  var common = 0;
  for (final SequenceDiff(:seq1Range) in SequenceDiff.invert(
    result.diffs,
    line1.length,
  )) {
    common += countNonSpace(line1, seq1Range.start, seq1Range.endExclusive);
  }
  final longerLength = countNonSpace(
    line1.length > line2.length ? line1 : line2,
    0,
    line1.length,
  );
  return longerLength > 10 && common / longerLength > 0.6;
}

List<LineRangeMapping> _joinCloseConsecutiveMoves(
  List<LineRangeMapping> moves,
) {
  mergeSort(moves, compare: _compareByOriginal);

  final result = <LineRangeMapping>[];
  for (final move in moves) {
    if (result.lastOrNull case final last?) {
      final originalDistance =
          move.original.startLineNumber - last.original.endLineNumberExclusive;
      final modifiedDistance =
          move.modified.startLineNumber - last.modified.endLineNumberExclusive;
      if (originalDistance >= 0 &&
          modifiedDistance >= 0 &&
          originalDistance + modifiedDistance <= 2) {
        result.last = last.join(move);
        continue;
      }
    }
    result.add(move);
  }
  return result;
}

List<LineRangeMapping> _removeMovesInSameDiff(
  List<DetailedLineRangeMapping> changes,
  Iterable<LineRangeMapping> moves,
) {
  final monotonousChanges = MonotonousArray(changes);
  return [
    for (final move in moves)
      if ((
            monotonousChanges.findLastMonotonous(
              (c) =>
                  c.original.startLineNumber <
                  move.original.endLineNumberExclusive,
            ),
            findLastMonotonous(
              changes,
              (c) =>
                  c.modified.startLineNumber <
                  move.modified.endLineNumberExclusive,
            ),
          )
          case (final original, final modified)
          when original == null || !identical(original, modified))
        move,
  ];
}
