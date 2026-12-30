import 'dart:math' as math;

import '../../../../base/common/char_code.dart';
import '../../../../base/common/strings.dart';
import '../../core/ranges/offset_range.dart';
import 'algorithms/diff_algorithm.dart';
import 'line_sequence.dart';
import 'lines_slice_char_sequence.dart';

/// Moves the diffs to where they read best, and joins those that meet.
List<SequenceDiff> optimizeSequenceDiffs(
  ISequence sequence1,
  ISequence sequence2,
  List<SequenceDiff> sequenceDiffs,
) {
  var result = sequenceDiffs;
  result = _joinSequenceDiffsByShifting(sequence1, sequence2, result);
  // Sometimes, calling this function twice improves the result.
  // Uncomment the second invocation and run the tests to see the difference.
  result = _joinSequenceDiffsByShifting(sequence1, sequence2, result);
  return _shiftSequenceDiffs(sequence1, sequence2, result);
}

/// This function fixes issues like this:
/// ```
/// import { Baz, Bar } from "foo";
/// ```
/// <->
/// ```
/// import { Baz, Bar, Foo } from "foo";
/// ```
/// Computed diff: [ {Add "," after Bar}, {Add "Foo " after space} }
/// Improved diff: [{Add ", Foo" after Bar}]
List<SequenceDiff> _joinSequenceDiffsByShifting(
  ISequence sequence1,
  ISequence sequence2,
  List<SequenceDiff> sequenceDiffs,
) {
  if (sequenceDiffs.isEmpty) {
    return sequenceDiffs;
  }
  final elements1 = sequence1.elements;
  final elements2 = sequence2.elements;

  // First move them all to the left as much as possible and join them if
  // possible
  final left = [sequenceDiffs.first];
  for (var i = 1; i < sequenceDiffs.length; i++) {
    final previous = left.last;
    var SequenceDiff(:seq1Range, :seq2Range) = sequenceDiffs[i];

    if (seq1Range.isEmpty || seq2Range.isEmpty) {
      final length = seq1Range.start - previous.seq1Range.endExclusive;
      var d = 0;
      while (d < length &&
          elements1[seq1Range.start - d - 1] ==
              elements1[seq1Range.endExclusive - d - 1] &&
          elements2[seq2Range.start - d - 1] ==
              elements2[seq2Range.endExclusive - d - 1]) {
        d++;
      }
      seq1Range = seq1Range.delta(-d);
      seq2Range = seq2Range.delta(-d);

      if (d == length) {
        // Merge previous and current diff
        left.last = SequenceDiff(
          OffsetRange(previous.seq1Range.start, seq1Range.endExclusive),
          OffsetRange(previous.seq2Range.start, seq2Range.endExclusive),
        );
        continue;
      }
    }
    left.add(SequenceDiff(seq1Range, seq2Range));
  }

  // Then move them all to the right and join them again if possible
  final right = <SequenceDiff>[];
  for (var i = 0; i < left.length - 1; i++) {
    final next = left[i + 1];
    var SequenceDiff(:seq1Range, :seq2Range) = left[i];

    if (seq1Range.isEmpty || seq2Range.isEmpty) {
      final length = next.seq1Range.start - seq1Range.endExclusive;
      var d = 0;
      while (d < length &&
          sequence1.isStronglyEqual(
            seq1Range.start + d,
            seq1Range.endExclusive + d,
          ) &&
          sequence2.isStronglyEqual(
            seq2Range.start + d,
            seq2Range.endExclusive + d,
          )) {
        d++;
      }
      seq1Range = seq1Range.delta(d);
      seq2Range = seq2Range.delta(d);

      if (d == length) {
        // Merge current and next diff
        left[i + 1] = SequenceDiff(
          OffsetRange(seq1Range.start, next.seq1Range.endExclusive),
          OffsetRange(seq2Range.start, next.seq2Range.endExclusive),
        );
        continue;
      }
    }
    right.add(SequenceDiff(seq1Range, seq2Range));
  }
  return right..add(left.last);
}

// align character level diffs at whitespace characters
// import { IBar } from "foo";
// import { I[Arr, I]Bar } from "foo";
// ->
// import { [IArr, ]IBar } from "foo";

// import { ITransaction, observableValue, transaction } from 'vs/base/common/observable';
// import { ITransaction, observable[FromEvent, observable]Value, transaction } from 'vs/base/common/observable';
// ->
// import { ITransaction, [observableFromEvent, ]observableValue, transaction } from 'vs/base/common/observable';

// collectBrackets(level + 1, levelPerBracketType);
// collectBrackets(level + 1, levelPerBracket[ + 1, levelPerBracket]Type);
// ->
// collectBrackets(level + 1, [levelPerBracket + 1, ]levelPerBracketType);

List<SequenceDiff> _shiftSequenceDiffs(
  ISequence sequence1,
  ISequence sequence2,
  List<SequenceDiff> sequenceDiffs,
) {
  final result = <SequenceDiff>[];
  for (final (i, diff) in sequenceDiffs.indexed) {
    // The elements between two diffs are equal, so that there are as many of
    // them in both sequences. One of them stays, so that the diffs do not touch.
    final maxBefore = i == 0
        ? diff.seq1Range.start
        : diff.seq1Range.start - result.last.seq1Range.endExclusive - 1;
    // The others already are as far to the right as they can be, see
    // _joinSequenceDiffsByShifting.
    final maxAfter = i == sequenceDiffs.length - 1
        ? sequence1.elements.length - diff.seq1Range.endExclusive
        : 0;

    if (diff.seq1Range.isEmpty) {
      result.add(
        _shiftDiffToBetterPosition(
          diff,
          sequence1,
          sequence2,
          maxBefore,
          maxAfter,
        ),
      );
    } else if (diff.seq2Range.isEmpty) {
      result.add(
        _shiftDiffToBetterPosition(
          diff.swap(),
          sequence2,
          sequence1,
          maxBefore,
          maxAfter,
        ).swap(),
      );
    } else {
      result.add(diff);
    }
  }
  return result;
}

/// Moves [diff], which is empty in [sequence1], by at most [maxBefore] elements
/// back or [maxAfter] forward.
SequenceDiff _shiftDiffToBetterPosition(
  SequenceDiff diff,
  ISequence sequence1,
  ISequence sequence2,
  int maxBefore,
  int maxAfter,
) {
  const maxShiftLimit = 100; // To prevent performance issues
  final offset1 = diff.seq1Range.start;
  final OffsetRange(start: start2, endExclusive: end2) = diff.seq2Range;

  maxBefore = math.min(maxBefore, maxShiftLimit - 1);
  var before = 0;
  while (before < maxBefore &&
      sequence2.isStronglyEqual(start2 - before - 1, end2 - before - 1)) {
    before++;
  }

  maxAfter = math.min(maxAfter, maxShiftLimit);
  var after = 0;
  while (after < maxAfter &&
      sequence2.isStronglyEqual(start2 + after, end2 + after)) {
    after++;
  }

  if (before == 0 && after == 0) {
    return diff;
  }

  // find best scored delta
  // A place between two lines that are far inside has a score below zero. When
  // all have one, the diff stays where it is.
  var bestDelta = 0;
  var bestScore = -1;
  for (var delta = -before; delta <= after; delta++) {
    final score =
        sequence1.getBoundaryScore(offset1 + delta) +
        sequence2.getBoundaryScore(start2 + delta) +
        sequence2.getBoundaryScore(end2 + delta);
    if (score > bestScore) {
      bestScore = score;
      bestDelta = delta;
    }
  }
  return diff.delta(bestDelta);
}

/// Joins the diffs with at most two elements between them. These are equal, so
/// that there are as many of them in both sequences.
List<SequenceDiff> removeShortMatches(List<SequenceDiff> sequenceDiffs) =>
    _joinWhere(
      sequenceDiffs,
      (last, next) => next.seq1Range.start - last.seq1Range.endExclusive <= 2,
    );

/// Joins each diff with the result before it when [shouldJoin].
List<SequenceDiff> _joinWhere(
  List<SequenceDiff> diffs,
  bool Function(SequenceDiff last, SequenceDiff next) shouldJoin,
) {
  final result = <SequenceDiff>[];
  for (final diff in diffs) {
    if (result.isNotEmpty && shouldJoin(result.last, diff)) {
      result.last = result.last.join(diff);
    } else {
      result.add(diff);
    }
  }
  return result;
}

/// Extends the diffs to the words that [findParent] finds, when less than two
/// thirds of the words are equal, or with [force] when not all of them is.
List<SequenceDiff> extendDiffsToEntireWordIfAppropriate(
  LinesSliceCharSequence sequence1,
  LinesSliceCharSequence sequence2,
  List<SequenceDiff> sequenceDiffs,
  OffsetRange? Function(LinesSliceCharSequence sequence, int offset)
  findParent, {
  bool force = false,
  ITimeout timeout = const InfiniteTimeout(),
}) {
  final equalMappings = SequenceDiff.invert(
    sequenceDiffs,
    sequence1.elements.length,
  );
  // The first of the mappings that are left.
  var nextIndex = 0;
  final additional = <SequenceDiff>[];
  // The end of the last word in the first sequence. When it is inside of an equal
  // part, the word in the second sequence ends at the same place.
  var lastEnd = 0;

  void scanWord(OffsetPair pair, SequenceDiff equalMapping) {
    if (pair.offset1 < lastEnd) {
      return;
    }

    final word1 = findParent(sequence1, pair.offset1);
    final word2 = findParent(sequence2, pair.offset2);
    if (word1 == null || word2 == null) {
      return;
    }
    var word = SequenceDiff(word1, word2);
    final equalPart = word.intersect(equalMapping)!;
    var equalChars = equalPart.seq1Range.length + equalPart.seq2Range.length;

    // The words do not touch previous equals mappings, as we would have
    // processed them already.
    // But they might touch the next ones.
    while (nextIndex < equalMappings.length) {
      final next = equalMappings[nextIndex];
      if (!next.seq1Range.intersects(word.seq1Range) &&
          !next.seq2Range.intersects(word.seq2Range)) {
        break;
      }

      // Because there is an intersection, we know that the words are not empty.
      final nextWord = SequenceDiff(
        findParent(sequence1, next.seq1Range.start)!,
        findParent(sequence2, next.seq2Range.start)!,
      );
      final equalPart = nextWord.intersect(next)!;
      equalChars += equalPart.seq1Range.length + equalPart.seq2Range.length;
      word = word.join(nextWord);

      if (word.seq1Range.endExclusive < next.seq1Range.endExclusive) {
        break;
      }
      // The word extends beyond the next equal mapping.
      nextIndex++;
    }

    final chars = word.seq1Range.length + word.seq2Range.length;
    if (force && equalChars < chars || equalChars * 3 < chars * 2) {
      additional.add(word);
    }
    lastEnd = word.seq1Range.endExclusive;
  }

  while (nextIndex < equalMappings.length && timeout.isValid) {
    final next = equalMappings[nextIndex++];
    if (next.seq1Range.isEmpty) {
      continue;
    }
    scanWord(next.starts, next);
    // The equal parts are not empty, so -1 gives us a character that is equal in
    // both parts.
    scanWord(next.endExclusives.delta(-1), next);
  }

  return _mergeSequenceDiffs(sequenceDiffs, additional);
}

List<SequenceDiff> _mergeSequenceDiffs(
  List<SequenceDiff> sequenceDiffs1,
  List<SequenceDiff> sequenceDiffs2,
) {
  if (sequenceDiffs2.isEmpty) {
    return sequenceDiffs1;
  }
  final all = <SequenceDiff>[];
  var i = 0;
  for (final diff in sequenceDiffs2) {
    while (i < sequenceDiffs1.length &&
        sequenceDiffs1[i].seq1Range.start < diff.seq1Range.start) {
      all.add(sequenceDiffs1[i++]);
    }
    all.add(diff);
  }
  all.addAll(sequenceDiffs1.skip(i));
  return _joinWhere(
    all,
    (last, next) => last.seq1Range.endExclusive >= next.seq1Range.start,
  );
}

/// Joins the diffs of lines with at most four characters between them that are
/// not whitespace, when one of the two is long.
List<SequenceDiff> removeVeryShortMatchingLinesBetweenDiffs(
  LineSequence sequence1,
  List<SequenceDiff> sequenceDiffs,
) {
  bool isLong(SequenceDiff diff) =>
      diff.seq1Range.length + diff.seq2Range.length > 5;

  return _joinRepeatedly(
    sequenceDiffs,
    (before, after) =>
        (isLong(before) || isLong(after)) &&
        !sequence1.hasMoreThan(
          4,
          OffsetRange(before.seq1Range.endExclusive, after.seq1Range.start),
        ),
  );
}

/// Calls [_joinWhere] until it changes nothing, at most eleven times.
List<SequenceDiff> _joinRepeatedly(
  List<SequenceDiff> diffs,
  bool Function(SequenceDiff before, SequenceDiff after) shouldJoin,
) {
  var result = diffs;
  for (var round = 0; round <= 10; round++) {
    final joined = _joinWhere(result, shouldJoin);
    if (joined.length == result.length) {
      return joined;
    }
    result = joined;
  }
  return result;
}

/// Joins long diffs with only a short text between them, and extends them over
/// what little is left of their first and last line.
List<SequenceDiff> removeVeryShortMatchingTextBetweenLongDiffs(
  LinesSliceCharSequence sequence1,
  LinesSliceCharSequence sequence2,
  List<SequenceDiff> sequenceDiffs, {
  ITimeout timeout = const InfiniteTimeout(),
}) {
  final elements1 = sequence1.elements;

  /// [range] without the whitespace at its ends.
  OffsetRange trim(OffsetRange range) {
    var OffsetRange(:start, endExclusive: end) = range;
    while (start < end && isTrimmed(elements1[start])) {
      start++;
    }
    while (end > start && isTrimmed(elements1[end - 1])) {
      end--;
    }
    return OffsetRange(start, end);
  }

  bool isShort(OffsetRange unchanged) {
    if (unchanged.length > 500 || sequence1.countLinesIn(unchanged) > 5) {
      return false;
    }
    final text = trim(unchanged);
    if (text.length > 20) {
      return false;
    }
    for (var i = text.start; i < text.endExclusive; i++) {
      if (elements1[i] case CharCode.lineFeed || CharCode.carriageReturn) {
        return false;
      }
    }
    return true;
  }

  // TODO: Maybe a neural net can be used to derive the result from these numbers
  const max = 2 * 40 + 50;
  double weight(LinesSliceCharSequence sequence, OffsetRange range) => _pow1_5(
    math.min(sequence.countLinesIn(range) * 40 + range.length, max).toDouble(),
  );
  double size(SequenceDiff diff) => _pow1_5(
    weight(sequence1, diff.seq1Range) + weight(sequence2, diff.seq2Range),
  );
  final threshold = _pow1_5(_pow1_5(max.toDouble())) * 1.3;

  final diffs = _joinRepeatedly(
    sequenceDiffs,
    (before, after) =>
        isShort(
          OffsetRange(before.seq1Range.endExclusive, after.seq1Range.start),
        ) &&
        size(before) + size(after) > threshold,
  );

  // Remove short suffixes/prefixes
  final result = <SequenceDiff>[];
  for (final (i, diff) in diffs.indexed) {
    var extended = diff;
    if (diff.seq1Range.length + diff.seq2Range.length > 100 &&
        timeout.isValid) {
      final lines = sequence1.extendToFullLines(diff.seq1Range);
      final prefix = OffsetRange(lines.start, diff.seq1Range.start);
      if (trim(prefix).length <= 3) {
        extended = extended.deltaStart(-prefix.length);
      }
      final suffix = OffsetRange(
        diff.seq1Range.endExclusive,
        lines.endExclusive,
      );
      if (trim(suffix).length <= 3) {
        extended = extended.deltaEnd(suffix.length);
      }
      extended = extended.intersect(
        SequenceDiff.fromOffsetPairs(
          i == 0 ? .zero : diffs[i - 1].endExclusives,
          i == diffs.length - 1 ? .max : diffs[i + 1].starts,
        ),
      )!;
    }
    // Two diffs overlap when both are extended over the text between them.
    if (result.isNotEmpty &&
        result.last.seq1Range.endExclusive >= extended.seq1Range.start) {
      result.last = result.last.join(extended);
    } else {
      result.add(extended);
    }
  }
  return result;
}

/// [value] to the power of 1.5, on every platform with the same bits.
double _pow1_5(double value) => value * math.sqrt(value);
