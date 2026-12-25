import 'dart:math' as math;
import 'dart:typed_data';

import '../../../core/ranges/offset_range.dart';
import 'diff_algorithm.dart';

/// An O(ND) diff algorithm.
DiffAlgorithmResult computeMyersDiff(
  ISequence seq1,
  ISequence seq2, {
  ITimeout timeout = const InfiniteTimeout(),
}) {
  // These are common special cases.
  // The early return improves performance dramatically.
  if (seq1.elements.isEmpty || seq2.elements.isEmpty) {
    return .trivial(seq1, seq2);
  }
  return switch (_MyersDiff(seq1.elements, seq2.elements).compute(timeout)) {
    null => .trivial(seq1, seq2, hitTimeout: true),
    final diffs => DiffAlgorithmResult(diffs, hitTimeout: false),
  };
}

/// Finds a shortest way from (0,0) to the ends of both texts. A step to the
/// right leaves out an element of the first text, a step down takes one of the
/// second, and a snake goes along equal elements.
///
/// A d-line is a way that uses exactly d steps. The diagonal k is the set of
/// points (x,y) with x-y = k, for example (1,0) and (2,1) for 1. A d-line ends
/// in one of the diagonals -d, -d + 2, ..., d. They are the row of d.
class _MyersDiff(
  final Int32List _elementsX, // Text on the x axis
  final Int32List _elementsY, // Text on the y axis
) {
  /// The diagonal k has the index k + [_zero]. There is room for those from
  /// -[_zero] to [_zero].
  ///
  /// The diagonal at the ends of both texts always has room.
  int _zero = math.max(
    _kFirstRoom,
    (_elementsX.length - _elementsY.length).abs(),
  );

  /// The X value of the longest d-line that ends in each diagonal, or -1.
  late Int32List _maxX = _newRow(_zero);

  /// The row of each d as bits: whether the last step of the longest d-line goes
  /// to the right. The way is made of them at the end, which needs much less
  /// memory than to keep the snakes of all d-lines.
  ///
  /// It has the first [_kKeptRows] rows and those of the current block.
  Uint32List _steps = Uint32List(64);

  /// Where the rows of a block begin in [_steps].
  late final int _blockStart;

  /// The diagonals before this one end below the grid. The way through the first
  /// one after them is better, so that they are irrelevant for the result.
  int _firstRelevant = -_elementsY.length;

  /// [_maxX] from the diagonal -d to d for the d before each block, from which
  /// the steps of the block can be found again.
  final List<Int32List> _blocks = [];

  /// Null if there was not enough time.
  List<SequenceDiff>? compute(ITimeout timeout) {
    // The diagonal that ends at the end of both texts.
    final end = _elementsX.length - _elementsY.length;
    var rowStart = 0;
    _maxX[_zero] = _getXAfterSnake(0, 0);
    for (var d = 1; ; d++) {
      if (!timeout.isValid) {
        return null;
      }
      if (d == 1 && end == 0 && _maxX[_zero] == _elementsX.length) {
        return []; // Both are equal.
      }
      final before = d - 1;
      if (before >= _kKeptRows && before % _kBlockLength == 0) {
        if (_blocks.isEmpty) {
          _blockStart = rowStart;
        }
        _blocks.add(_maxX.sublist(_zero - before, _zero + d));
        rowStart = _blockStart;
      }
      _addRow(d, rowStart, -d, d);
      if (_maxX[_zero + end] == _elementsX.length) {
        return _wayTo(end, d, rowStart);
      }
      rowStart += _wordCount(d);
    }
  }

  /// Finds the longest d-lines from the (d-1)-lines, for the diagonals from
  /// [first] to [last], and writes their steps from [rowStart] on.
  void _addRow(int d, int rowStart, int first, int last) {
    if (d >= _zero) {
      final zero = _kGrowth * _zero;
      _maxX = _newRow(zero)..setAll(zero - _zero, _maxX);
      _zero = zero;
    }
    final rowEnd = rowStart + _wordCount(d);
    if (rowEnd > _steps.length) {
      _steps = Uint32List(_kGrowth * rowEnd)..setAll(0, _steps);
    }
    final elementsX = _elementsX;
    final elementsY = _elementsY;
    final lengthX = elementsX.length;
    final lengthY = elementsY.length;
    final zero = _zero;
    final maxX = _maxX;
    final steps = _steps;
    final lower = -_bound(d, lengthY);
    final upper = math.min(last, _bound(d, lengthX));

    // Not below 0 before it is halved: `>>` has another result on the web then.
    var i = math.max(0, math.max(first, _firstRelevant) - lower + 1) >> 1;
    var word = 0;
    for (var k = lower + 2 * i; k <= upper; k += 2, i++) {
      // We can use the X values of (d-1)-lines to compute X value of the longest
      // d-lines.
      // We take a vertical non-diagonal (add a symbol in seqX)
      final top = maxX[zero + k + 1];
      // We take a horizontal non-diagonal (+1 x) (delete a symbol in seqX)
      final left = maxX[zero + k - 1] + 1;
      var x = top;
      if (left > top) {
        // To the right of the end is no way on. The point at the end was
        // already reached from above, so that no shortest way comes here.
        x = math.min(left, lengthX);
        word |= 1 << (i & 31);
      }
      if (i & 31 == 31) {
        steps[rowStart + (i >> 5)] = word;
        word = 0;
      }
      var y = x - k;
      if (y > lengthY) {
        _firstRelevant = k + 1;
        continue;
      }
      while (x < lengthX && y < lengthY && elementsX[x] == elementsY[y]) {
        x++;
        y++;
      }
      maxX[zero + k] = x;
    }
    if (i & 31 != 0) {
      steps[rowStart + (i >> 5)] = word;
    }
  }

  /// The last diagonal of the row of [d] on the side of a text with [length].
  /// Those after its end cannot influence the result.
  static int _bound(int d, int length) =>
      math.min(d, length - (d - length) % 2);

  /// The length of the row of [d] in [_steps].
  int _wordCount(int d) =>
      ((_bound(d, _elementsX.length) + _bound(d, _elementsY.length)) >> 6) + 1;

  /// A [_maxX] without values that has room up to the diagonal [zero].
  static Int32List _newRow(int zero) {
    final result = Int32List(2 * zero + 1);
    return result..fillRange(0, result.length, -1);
  }

  /// What the longest d-line changes that ends in the diagonal [end]. The row of
  /// [d] in [_steps] begins at [rowStart].
  List<SequenceDiff> _wayTo(int end, int d, int rowStart) {
    // The diagonals from the end to the start.
    final diagonals = [end];
    var k = end;
    for (var row = d, start = rowStart; row > 0;) {
      final i = (k + _bound(row, _elementsY.length)) >> 1;
      final isRight = _steps[start + (i >> 5)] >> (i & 31) & 1 == 1;
      k += isRight ? -1 : 1;
      diagonals.add(k);
      row--;
      if (row > _kKeptRows && row % _kBlockLength == 0) {
        start = _findBlock(row, k);
      } else {
        start = (row == _kKeptRows ? _blockStart : start) - _wordCount(row);
      }
    }

    final result = <SequenceDiff>[];
    var endX = 0;
    var endY = 0;
    void add(int x, int y) {
      if (x != endX || y != endY) {
        result.add(SequenceDiff(OffsetRange(endX, x), OffsetRange(endY, y)));
      }
    }

    var x = 0;
    var previous = diagonals.last;
    for (final k in diagonals.reversed) {
      if (k > previous) {
        x++;
      }
      final snakeEnd = _getXAfterSnake(x, x - k);
      if (snakeEnd != x) {
        add(x, x - k);
        endX = snakeEnd;
        endY = snakeEnd - k;
        x = snakeEnd;
      }
      previous = k;
    }
    add(_elementsX.length, _elementsY.length);
    return result;
  }

  /// Writes the steps of the block again that ends with [d], as far as a way to
  /// the diagonal [k] can need them. Returns where the row of [d] begins.
  int _findBlock(int d, int k) {
    final before = d - _kBlockLength;
    _firstRelevant = -_elementsY.length;
    _maxX = _newRow(_zero)
      ..setAll(_zero - before, _blocks[(before - _kKeptRows) ~/ _kBlockLength]);
    var rowStart = _blockStart;
    for (var row = before + 1; ; row++) {
      _addRow(row, rowStart, k - (d - row), k + (d - row));
      if (row == d) {
        return rowStart;
      }
      rowStart += _wordCount(row);
    }
  }

  int _getXAfterSnake(int x, int y) {
    while (x < _elementsX.length &&
        y < _elementsY.length &&
        _elementsX[x] == _elementsY[y]) {
      x++;
      y++;
    }
    return x;
  }
}

/// How many diagonals there is room for at first on each side.
const _kFirstRoom = 16;

/// How much larger a list becomes than what it has to hold.
const _kGrowth = 2;

/// The steps of the rows after these are kept for one block only. What is saved
/// for each block needs a sixteenth of the memory of all steps. A multiple of
/// [_kBlockLength].
const _kKeptRows = 4096;

const _kBlockLength = 1024;
