import 'dart:typed_data';

import '../../../core/ranges/offset_range.dart';
import 'diff_algorithm.dart';

const _kSkipFirst = 1;
const _kSkipSecond = 2;
const _kAlign = 3;

/// A O(MN) diffing algorithm that supports a score function.
///
/// [equalityScore] is asked for equal elements only, which have the score 1
/// without it.
DiffAlgorithmResult computeDynamicProgrammingDiff(
  ISequence sequence1,
  ISequence sequence2, {
  ITimeout timeout = const InfiniteTimeout(),
  double Function(int offset1, int offset2)? equalityScore,
}) {
  final elements1 = sequence1.elements;
  final elements2 = sequence2.elements;
  final length1 = elements1.length;
  final length2 = elements2.length;
  if (length1 == 0 || length2 == 0) {
    return .trivial(sequence1, sequence2);
  }

  // What the best alignment does last with the elements s1 and s2, at
  // `s1 * length2 + s2`.
  final directions = Uint8List(length1 * length2);
  // For the elements up to s1 and s2: the best score, and how many elements were
  // aligned last without a gap. Only the row before is needed, so that a row
  // takes the place of the one before it.
  final scores = Float64List(length2);
  final lengths = Int32List(length2);

  for (var s1 = 0; s1 < length1; s1++) {
    if (!timeout.isValid) {
      return .trivial(sequence1, sequence2, hitTimeout: true);
    }
    final element1 = elements1[s1];
    final row = s1 * length2;
    // The values at s2 - 1, in this row and in the one before.
    var verticalScore = 0.0;
    var diagonalScore = 0.0;
    var diagonalLength = 0;
    for (var s2 = 0; s2 < length2; s2++) {
      final horizontalScore = scores[s2];
      final previousLength = lengths[s2];

      final int direction;
      var length = 0;
      var score = -1.0;
      if (element1 == elements2[s2]) {
        // Prefer consecutive diagonals
        score =
            diagonalScore +
            diagonalLength +
            (equalityScore == null ? 1 : equalityScore(s1, s2));
      }
      if (score >= horizontalScore && score >= verticalScore) {
        // Prefer diagonals
        direction = _kAlign;
        length = diagonalLength + 1;
      } else if (horizontalScore >= verticalScore) {
        direction = _kSkipFirst;
        score = horizontalScore;
      } else {
        direction = _kSkipSecond;
        score = verticalScore;
      }
      directions[row + s2] = direction;
      scores[s2] = score;
      lengths[s2] = length;

      verticalScore = score;
      diagonalScore = horizontalScore;
      diagonalLength = previousLength;
    }
  }

  return _alignment(directions, length1, length2);
}

/// Like [computeDynamicProgrammingDiff], but the scores are added without
/// rounding, so that two ways through the same elements have the same score.
///
/// [equalityScore] gives integers, of which [unit] is the score 1. The sum of
/// all of them has to be below 2^53, and [unit] has to be a small number times a
/// power of 2.
DiffAlgorithmResult computeExactDynamicProgrammingDiff(
  ISequence sequence1,
  ISequence sequence2, {
  required double Function(int offset1, int offset2) equalityScore,
  required int unit,
  ITimeout timeout = const InfiniteTimeout(),
}) {
  final elements1 = sequence1.elements;
  final elements2 = sequence2.elements;
  final length1 = elements1.length;
  final length2 = elements2.length;
  if (length1 == 0 || length2 == 0) {
    return .trivial(sequence1, sequence2);
  }

  final directions = Uint8List(length1 * length2);
  // The best score is the sum of two numbers, as it can need more bits than a
  // double has: what the elements give, and what the lengths give.
  final scores = Float64List(length2);
  final bonuses = Float64List(length2);
  final lengths = Int32List(length2);

  for (var s1 = 0; s1 < length1; s1++) {
    if (!timeout.isValid) {
      return .trivial(sequence1, sequence2, hitTimeout: true);
    }
    final element1 = elements1[s1];
    final row = s1 * length2;
    var verticalScore = 0.0;
    var verticalBonus = 0.0;
    var diagonalScore = 0.0;
    var diagonalBonus = 0.0;
    var diagonalLength = 0;
    for (var s2 = 0; s2 < length2; s2++) {
      final horizontalScore = scores[s2];
      final horizontalBonus = bonuses[s2];
      final previousLength = lengths[s2];

      var direction = _kSkipFirst;
      var score = horizontalScore;
      var bonus = horizontalBonus;
      var length = 0;
      // Both differences are exact, and so is the sign of their sum.
      if ((horizontalBonus - verticalBonus) +
              (horizontalScore - verticalScore) <
          0) {
        direction = _kSkipSecond;
        score = verticalScore;
        bonus = verticalBonus;
      }
      if (element1 == elements2[s2]) {
        // Prefer consecutive diagonals
        final alignedScore = diagonalScore + equalityScore(s1, s2);
        final alignedBonus = diagonalBonus + diagonalLength * unit;
        if ((alignedBonus - bonus) + (alignedScore - score) >= 0) {
          // Prefer diagonals
          direction = _kAlign;
          score = alignedScore;
          bonus = alignedBonus;
          length = diagonalLength + 1;
        }
      }
      directions[row + s2] = direction;
      scores[s2] = score;
      bonuses[s2] = bonus;
      lengths[s2] = length;

      verticalScore = score;
      verticalBonus = bonus;
      diagonalScore = horizontalScore;
      diagonalBonus = horizontalBonus;
      diagonalLength = previousLength;
    }
  }
  return _alignment(directions, length1, length2);
}

/// What the way through [directions] changes that ends with the last elements.
DiffAlgorithmResult _alignment(Uint8List directions, int length1, int length2) {
  final result = <SequenceDiff>[];
  var end1 = length1;
  var end2 = length2;

  void reportAligned(int s1, int s2) {
    if (s1 + 1 != end1 || s2 + 1 != end2) {
      result.add(
        SequenceDiff(OffsetRange(s1 + 1, end1), OffsetRange(s2 + 1, end2)),
      );
    }
    end1 = s1;
    end2 = s2;
  }

  var s1 = length1 - 1;
  var s2 = length2 - 1;
  while (s1 >= 0 && s2 >= 0) {
    switch (directions[s1 * length2 + s2]) {
      case _kAlign:
        reportAligned(s1, s2);
        s1--;
        s2--;
      case _kSkipFirst:
        s1--;
      default:
        s2--;
    }
  }
  reportAligned(-1, -1);
  return DiffAlgorithmResult(result.reversed.toList(), hitTimeout: false);
}
