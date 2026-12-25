import 'dart:math' as math;
import 'dart:typed_data';

import '../../../core/ranges/offset_range.dart';
import 'diff_algorithm.dart';

/// An O(ND) diff algorithm that has a quadratic space worst-case complexity.
DiffAlgorithmResult computeMyersDiff(
  ISequence seq1,
  ISequence seq2, {
  ITimeout timeout = const InfiniteTimeout(),
}) {
  final elementsX = seq1.elements; // Text on the x axis
  final elementsY = seq2.elements; // Text on the y axis
  final lengthX = elementsX.length;
  final lengthY = elementsY.length;
  // These are common special cases.
  // The early return improves performance dramatically.
  if (lengthX == 0 || lengthY == 0) {
    return .trivial(seq1, seq2);
  }

  int getXAfterSnake(int x, int y) {
    while (x < lengthX && y < lengthY && elementsX[x] == elementsY[y]) {
      x++;
      y++;
    }
    return x;
  }

  // A d-line is a path from (0,0) to (x,y) that uses exactly d non-diagonals.
  // The diagonal k is the set of points (x,y) with x-y = k, for example (1,0)
  // and (2,1) for 1. The diagonals from -(lengthY + 1) to lengthX + 1 occur, and
  // k has the index k + zero.
  final zero = lengthY + 1;
  // The X value of the longest d-line that ends in each diagonal.
  final maxX = Int32List(lengthX + lengthY + 3);
  // The last snake of that line.
  final paths = List<_SnakePath?>.filled(maxX.length, null);

  final start = getXAfterSnake(0, 0);
  maxX[zero] = start;
  if (start != 0) {
    paths[zero] = _SnakePath(null, 0, 0, start);
  }

  // The diagonal that ends at the end of both texts.
  final end = zero + lengthX - lengthY;
  search:
  for (var d = 1; ; d++) {
    if (!timeout.isValid) {
      return .trivial(seq1, seq2, hitTimeout: true);
    }
    // The paper has `for (k = -d; k <= d; k += 2)`, but we can ignore diagonals
    // that cannot influence the result.
    final int lowerBound = zero - math.min(d, lengthY + d % 2);
    final int upperBound = zero + math.min(d, lengthX + d % 2);
    for (var k = lowerBound; k <= upperBound; k += 2) {
      // We can use the X values of (d-1)-lines to compute X value of the longest
      // d-lines.
      // We take a vertical non-diagonal (add a symbol in seqX)
      final maxXofDLineTop = k == upperBound ? -1 : maxX[k + 1];
      // We take a horizontal non-diagonal (+1 x) (delete a symbol in seqX)
      final maxXofDLineLeft = k == lowerBound ? -1 : maxX[k - 1] + 1;
      final x = math.min(math.max(maxXofDLineTop, maxXofDLineLeft), lengthX);
      final y = x - (k - zero);
      if (y > lengthY) {
        // This diagonal is irrelevant for the result.
        continue;
      }
      final newMaxX = getXAfterSnake(x, y);
      maxX[k] = newMaxX;
      final lastPath = x == maxXofDLineTop ? paths[k + 1] : paths[k - 1];
      paths[k] = newMaxX == x
          ? lastPath
          : _SnakePath(lastPath, x, y, newMaxX - x);

      if (k == end && newMaxX == lengthX) {
        break search;
      }
    }
  }

  final result = <SequenceDiff>[];
  var nextX = lengthX;
  var nextY = lengthY;
  void reportUntil(int endX, int endY) {
    if (endX != nextX || endY != nextY) {
      result.add(
        SequenceDiff(OffsetRange(endX, nextX), OffsetRange(endY, nextY)),
      );
    }
  }

  for (var path = paths[end]; path != null; path = path.previous) {
    reportUntil(path.x + path.length, path.y + path.length);
    nextX = path.x;
    nextY = path.y;
  }
  reportUntil(0, 0);
  return DiffAlgorithmResult(result.reversed.toList(), hitTimeout: false);
}

/// Equal elements, and those before them on the way to the start.
class const _SnakePath(
  final _SnakePath? previous,
  final int x,
  final int y,
  final int length,
);
