import 'dart:math' as math;
import 'dart:typed_data';

import '../strings.dart';
import 'diff_change.dart';

/// The changes from [original] to [modified], as offsets in the strings. A
/// surrogate pair is never split.
///
/// [pretty] moves the changes to where a reader expects them.
List<DiffChange> stringDiff(
  String original,
  String modified, {
  required bool pretty,
}) {
  if (!_containsSurrogatePair(original) && !_containsSurrogatePair(modified)) {
    return LcsDiff(
      .ofText(original),
      .ofText(modified),
    ).computeDiff(pretty: pretty).changes;
  }

  final (originalCodePoints, originalOffsets) = _codePoints(original);
  final (modifiedCodePoints, modifiedOffsets) = _codePoints(modified);
  final (:changes, quitEarly: _) = LcsDiff(
    DiffSequence(originalCodePoints),
    DiffSequence(modifiedCodePoints),
  ).computeDiff(pretty: pretty);
  return [
    for (final change in changes)
      .between(
        originalOffsets[change.originalStart],
        originalOffsets[change.originalEnd],
        modifiedOffsets[change.modifiedStart],
        modifiedOffsets[change.modifiedEnd],
      ),
  ];
}

bool _containsSurrogatePair(String value) {
  for (var i = 0; i + 1 < value.length; i++) {
    if (isHighSurrogate(value.codeUnitAt(i)) &&
        isLowSurrogate(value.codeUnitAt(i + 1))) {
      return true;
    }
  }
  return false;
}

/// The code points of [source], and where each of them starts, also the one
/// after the last.
(Int32List, Int32List) _codePoints(String source) {
  final codePoints = <int>[];
  final offsets = <int>[];
  for (final runes = source.runes.iterator; runes.moveNext();) {
    codePoints.add(runes.current);
    offsets.add(runes.rawIndex);
  }
  offsets.add(source.length);
  return (Int32List.fromList(codePoints), Int32List.fromList(offsets));
}

/// What [LcsDiff] compares.
class const DiffSequence(
  /// Equal elements have the same number.
  final Int32List elements, [

  /// The text of each element, when the elements are lines. An empty one is a
  /// good place for a change to end, and of several common parts the one with
  /// the longer texts is better.
  final List<String>? texts,

  /// What each element was before it was made comparable. A change does not move
  /// so that it ends with two equal elements of which these differ.
  final List<String>? originals,
]) {
  new ofText(String text) : this(Int32List.fromList(text.codeUnits));

  /// Whether one of the ends of the part from [start] to [end] is a good place
  /// for the end of a change.
  bool _isBoundary(int start, int end) {
    bool isAt(int index) =>
        index <= 0 ||
        index >= elements.length - 1 ||
        (texts != null && _whitespace.hasMatch(texts![index]));
    return isAt(start) ||
        isAt(start - 1) ||
        (end > start && (isAt(end - 1) || isAt(end)));
  }

  static final _whitespace = RegExp(r'^\s*$');
}

/// How many rounds [LcsDiff] keeps its steps for. When the ways have not met until
/// then, it divides the sequences at the point where they meet.
const _kKeptRounds = 1448;

/// For how many rounds [LcsDiff] has room at first. The room doubles.
const _kFirstRoom = 16;

typedef DiffResult = ({
  List<DiffChange> changes,

  /// Whether the caller has ended the search, so that there can be more equal
  /// elements than the changes leave.
  bool quitEarly,
});

/// An implementation of the difference algorithm described in "An O(ND)
/// Difference Algorithm and its variations" by Eugene W. Myers.
///
/// It searches from both ends until the ways meet.
class LcsDiff(
  final DiffSequence _original,
  final DiffSequence _modified, {

  /// Is asked after each round whether the search shall go on. Gets how far the
  /// round came in the original sequence, and how many equal elements lie on the
  /// way there.
  final bool Function(int furthestOriginalIndex, int matchLengthOfLongest)?
  _continueProcessing,
}) {
  final List<DiffChange> _changes = [];

  DiffResult computeDiff({required bool pretty}) {
    _changes.clear();
    final isComplete = _compute(
      0,
      _original.elements.length,
      0,
      _modified.elements.length,
    );
    if (pretty) {
      _prettify();
    }
    return (changes: _changes, quitEarly: !isComplete);
  }

  /// Adds the changes in the given parts of the sequences to [_changes]. Returns
  /// whether the search came to its end.
  bool _compute(
    int originalStart,
    int originalEnd,
    int modifiedStart,
    int modifiedEnd,
  ) {
    final original = _original.elements;
    final modified = _modified.elements;

    // Find the start of the differences
    while (originalStart < originalEnd &&
        modifiedStart < modifiedEnd &&
        original[originalStart] == modified[modifiedStart]) {
      originalStart++;
      modifiedStart++;
    }

    // Find the end of the differences
    while (originalEnd > originalStart &&
        modifiedEnd > modifiedStart &&
        original[originalEnd - 1] == modified[modifiedEnd - 1]) {
      originalEnd--;
      modifiedEnd--;
    }

    final change = DiffChange.between(
      originalStart,
      originalEnd,
      modifiedStart,
      modifiedEnd,
    );
    if (change.originalLength == 0 || change.modifiedLength == 0) {
      if (change.originalLength != change.modifiedLength) {
        _add(change);
      }
      return true;
    }
    return _search(change);
  }

  /// Finds the changes in [part], whose first elements differ, and also its last
  /// ones.
  ///
  /// A point (x, y) lies before the element x of the original sequence and the
  /// element y of the modified one, both counted from the start of [part]. It is
  /// on the diagonal x - y.
  bool _search(DiffChange part) {
    final DiffChange(
      originalStart: start1,
      originalLength: length1,
      modifiedStart: start2,
      modifiedLength: length2,
    ) = part;
    final original = _original.elements;
    final modified = _modified.elements;
    // The diagonal that ends at the end of both. The ways meet in a round from
    // the start when it is odd, and else in one from the end.
    final delta = length1 - length2;

    // The x of the furthest point on each diagonal, for the ways from the start
    // and for those from the end. The latter begin on the diagonal [delta], and
    // have it in the middle.
    var middle = math.min(_kFirstRoom, length1 + length2 + 1);
    var forward = Int32List(2 * middle + 1);
    var reverse = Int32List(2 * middle + 1);
    reverse[middle] = length1;
    final forwardSteps = _Steps(length2);
    final reverseSteps = _Steps(length1);

    for (var round = 1; ; round++) {
      if (round >= middle) {
        final next = 2 * middle;
        forward = Int32List(2 * next + 1)..setAll(next - middle, forward);
        reverse = Int32List(2 * next + 1)..setAll(next - middle, reverse);
        middle = next;
      }
      final isKept = round <= _kKeptRounds;
      if (isKept) {
        forwardSteps.addRound(round);
        reverseSteps.addRound(round);
      }
      final first = -_bound(round, length2);
      final last = _bound(round, length1);

      // Run the algorithm in the forward direction
      var furthestX = 0;
      var furthestY = 0;
      for (var k = first; k <= last; k += 2) {
        // Take the way whose point is further away from the start.
        final before = forward[middle + k - 1];
        final after = forward[middle + k + 1];
        final isDeletion = k != first && (k == last || before >= after);
        var x = isDeletion ? before + 1 : after;
        final firstX = x;
        var y = x - k;
        while (x < length1 &&
            y < length2 &&
            original[start1 + x] == modified[start2 + y]) {
          x++;
          y++;
        }
        forward[middle + k] = x;
        if (isKept) {
          forwardSteps.add(isDeletion: isDeletion);
        }
        if (x + y > furthestX + furthestY) {
          furthestX = x;
          furthestY = y;
        }

        if (delta.isOdd && (k - delta).abs() < round) {
          final other = reverse[middle + k - delta];
          if (x >= other) {
            if (firstX > other || !isKept) {
              return _divide(part, x, y);
            }
            _addForward(part, forwardSteps, round, k);
            _addReverse(part, reverseSteps, round - 1, k - delta);
            return true;
          }
        }
      }

      // Check to see if we should be quitting early, before moving on to the next
      // iteration.
      final matchLength = (furthestX + furthestY - round) ~/ 2;
      if (_continueProcessing case final continueProcessing?
          when !continueProcessing(start1 + furthestX - 1, matchLength)) {
        if (matchLength > 0 && isKept) {
          _addForward(part, forwardSteps, round, furthestX - furthestY);
          _add(
            .between(
              start1 + furthestX,
              part.originalEnd,
              start2 + furthestY,
              part.modifiedEnd,
            ),
          );
        } else {
          _add(part);
        }
        return false;
      }

      // Run the algorithm in the reverse direction. The diagonals are counted from
      // [delta] here.
      final firstBack = -_bound(round, length1);
      final lastBack = _bound(round, length2);
      for (var k = firstBack; k <= lastBack; k += 2) {
        final before = reverse[middle + k - 1];
        final after = reverse[middle + k + 1];
        final isDeletion = k == firstBack || (k != lastBack && before >= after);
        var x = isDeletion ? after - 1 : before;
        final firstX = x;
        var y = x - k - delta;
        while (x > 0 &&
            y > 0 &&
            original[start1 + x - 1] == modified[start2 + y - 1]) {
          x--;
          y--;
        }
        reverse[middle + k] = x;
        if (isKept) {
          reverseSteps.add(isDeletion: isDeletion);
        }

        if (delta.isEven && (k + delta).abs() <= round) {
          final other = forward[middle + k + delta];
          if (x <= other) {
            if (firstX < other || !isKept) {
              return _divide(part, x, y);
            }
            _addForward(part, forwardSteps, round, k + delta);
            _addReverse(part, reverseSteps, round, k);
            return true;
          }
        }
      }
    }
  }

  /// The last diagonal of a round on the side of a sequence with [length]. Those
  /// after its end cannot influence the result.
  static int _bound(int round, int length) =>
      math.min(round, length - (round - length) % 2);

  /// Finds the changes of [part] before the point ([x], [y]) and after it.
  bool _divide(DiffChange part, int x, int y) {
    final middle1 = part.originalStart + x;
    final middle2 = part.modifiedStart + y;
    if (_compute(part.originalStart, middle1, part.modifiedStart, middle2)) {
      return _compute(middle1, part.originalEnd, middle2, part.modifiedEnd);
    }
    // There was no time to finish the first half, so there is none for this one.
    _add(.between(middle1, part.originalEnd, middle2, part.modifiedEnd));
    return false;
  }

  /// Adds the changes on the way from the start of [part] to the diagonal [k],
  /// on which it is after [rounds].
  void _addForward(DiffChange part, _Steps steps, int rounds, int k) {
    final original = _original.elements;
    final modified = _modified.elements;
    final DiffChange(:originalEnd, :modifiedEnd) = part;
    var x = part.originalStart;
    var y = part.modifiedStart;
    var x0 = x;
    var y0 = y;
    for (final isDeletion in steps.wayTo(rounds, k, direction: 1)) {
      if (x < originalEnd && y < modifiedEnd && original[x] == modified[y]) {
        _add(.between(x0, x, y0, y));
        do {
          x++;
          y++;
        } while (x < originalEnd &&
            y < modifiedEnd &&
            original[x] == modified[y]);
        x0 = x;
        y0 = y;
      }
      isDeletion == 1 ? x++ : y++;
    }
    _add(.between(x0, x, y0, y));
  }

  /// The same for the way from the end of [part]. The changes come in the order
  /// of the sequences.
  void _addReverse(DiffChange part, _Steps steps, int rounds, int k) {
    final original = _original.elements;
    final modified = _modified.elements;
    final DiffChange(:originalStart, :modifiedStart) = part;
    var x = part.originalEnd;
    var y = part.modifiedEnd;
    var x0 = x;
    var y0 = y;
    final changes = <DiffChange>[];
    for (final isDeletion in steps.wayTo(rounds, k, direction: -1)) {
      if (x > originalStart &&
          y > modifiedStart &&
          original[x - 1] == modified[y - 1]) {
        changes.add(.between(x, x0, y, y0));
        do {
          x--;
          y--;
        } while (x > originalStart &&
            y > modifiedStart &&
            original[x - 1] == modified[y - 1]);
        x0 = x;
        y0 = y;
      }
      isDeletion == 1 ? x-- : y--;
    }
    changes.add(.between(x, x0, y, y0));
    changes.reversed.forEach(_add);
  }

  /// Adds [change], or joins it with the one before it when no element lies
  /// between them. The search can divide a change into two.
  void _add(DiffChange change) {
    if (_changes.lastOrNull case final last? when last.touches(change)) {
      _changes.last = last.join(change);
    } else {
      _changes.add(change);
    }
  }

  /// Shifts the given changes to provide a more intuitive diff.
  /// While the first element in a diff matches the first element after the diff,
  /// we shift the diff down.
  void _prettify() {
    // Shift all the changes down first
    for (var i = 0; i < _changes.length; i++) {
      final next = _changes.elementAtOrNull(i + 1);
      _changes[i] = _shiftDown(
        _changes[i],
        next?.originalStart ?? _original.elements.length,
        next?.modifiedStart ?? _modified.elements.length,
      );
      if (_joinWithNext(i)) {
        i--;
      }
    }

    // Shift changes back up until we hit empty or whitespace-only lines
    for (var i = _changes.length - 1; i >= 0; i--) {
      if (i == _changes.length) {
        continue; // The last two were joined.
      }
      final previous = i == 0 ? null : _changes[i - 1];
      _changes[i] = _shiftUp(
        _changes[i],
        previous?.originalEnd ?? 0,
        previous?.modifiedEnd ?? 0,
      );
      if (i > 0 && _joinWithNext(i - 1)) {
        i++; // The change after it has more room now.
      }
    }

    // There could be multiple longest common substrings.
    // Give preference to the ones containing longer lines
    if ((_original.texts, _modified.texts) case (final texts?, _?)) {
      for (var i = 1; i < _changes.length; i++) {
        _moveCommonPart(i, texts);
      }
    }
  }

  /// Joins the changes [i] and [i] + 1 when nothing lies between them.
  bool _joinWithNext(int i) {
    if (i + 1 >= _changes.length || !_changes[i].touches(_changes[i + 1])) {
      return false;
    }
    _changes[i] = _changes[i].join(_changes[i + 1]);
    _changes.removeAt(i + 1);
    return true;
  }

  DiffChange _shiftDown(DiffChange change, int originalStop, int modifiedStop) {
    final original = _original.elements;
    final modified = _modified.elements;
    var DiffChange(:originalStart, :originalEnd, :modifiedStart, :modifiedEnd) =
        change;
    while (originalEnd < originalStop &&
        modifiedEnd < modifiedStop &&
        (originalStart == originalEnd ||
            original[originalStart] == original[originalEnd]) &&
        (modifiedStart == modifiedEnd ||
            modified[modifiedStart] == modified[modifiedEnd])) {
      if (_areOriginalsEqual(originalEnd, modifiedEnd) &&
          !_areOriginalsEqual(originalStart, modifiedStart)) {
        // moving the change down would create an equal change, but the elements
        // are not strict equal
        break;
      }
      originalStart++;
      originalEnd++;
      modifiedStart++;
      modifiedEnd++;
    }
    return .between(originalStart, originalEnd, modifiedStart, modifiedEnd);
  }

  bool _areOriginalsEqual(int originalIndex, int modifiedIndex) =>
      _original.elements[originalIndex] == _modified.elements[modifiedIndex] &&
      _original.originals?[originalIndex] ==
          _modified.originals?[modifiedIndex];

  DiffChange _shiftUp(DiffChange change, int originalStop, int modifiedStop) {
    final original = _original.elements;
    final modified = _modified.elements;
    final DiffChange(
      :originalStart,
      :originalEnd,
      :modifiedStart,
      :modifiedEnd,
    ) = change;
    DiffChange shifted(int delta) => .between(
      originalStart - delta,
      originalEnd - delta,
      modifiedStart - delta,
      modifiedEnd - delta,
    );

    var bestDelta = 0;
    var bestScore = _boundaryScore(change);
    final max = math.min(
      originalStart - originalStop,
      modifiedStart - modifiedStop,
    );
    for (var delta = 1; delta <= max; delta++) {
      if (originalStart != originalEnd &&
          original[originalStart - delta] != original[originalEnd - delta]) {
        break;
      }
      if (modifiedStart != modifiedEnd &&
          modified[modifiedStart - delta] != modified[modifiedEnd - delta]) {
        break;
      }
      final touchesPrevious =
          originalStart - delta == originalStop &&
          modifiedStart - delta == modifiedStop;
      final score = (touchesPrevious ? 5 : 0) + _boundaryScore(shifted(delta));
      if (score > bestScore) {
        bestScore = score;
        bestDelta = delta;
      }
    }
    return shifted(bestDelta);
  }

  int _boundaryScore(DiffChange change) =>
      (_original._isBoundary(change.originalStart, change.originalEnd)
          ? 1
          : 0) +
      (_modified._isBoundary(change.modifiedStart, change.modifiedEnd) ? 1 : 0);

  /// Looks for a common part with longer lines than the one between the changes
  /// [i] - 1 and [i], in the same place.
  void _moveCommonPart(int i, List<String> texts) {
    final before = _changes[i - 1];
    final after = _changes[i];
    final whole = before.join(after);
    final length = after.originalStart - before.originalEnd;
    // Avoid wasting a lot of time with these searches
    if (length >= 5 ||
        whole.originalLength >= 20 ||
        whole.modifiedLength >= 20) {
      return;
    }

    /// The length of the common part that starts at [start1] and [start2], or 0
    /// if there is none.
    int score(int start1, int start2) {
      var score = 0;
      for (var i = 0; i < length; i++) {
        if (_original.elements[start1 + i] != _modified.elements[start2 + i]) {
          return 0;
        }
        score += texts[start1 + i].length;
      }
      return score;
    }

    var bestScore = 0;
    var best1 = before.originalEnd;
    var best2 = before.modifiedEnd;
    for (var i = whole.originalStart; i <= whole.originalEnd - length; i++) {
      for (var j = whole.modifiedStart; j <= whole.modifiedEnd - length; j++) {
        final current = score(i, j);
        if (current > bestScore) {
          bestScore = current;
          best1 = i;
          best2 = j;
        }
      }
    }
    if (bestScore == 0) {
      return;
    }
    // switch to another sequence that has a better score
    _changes[i - 1] = .between(
      whole.originalStart,
      best1,
      whole.modifiedStart,
      best2,
    );
    _changes[i] = .between(
      best1 + length,
      whole.originalEnd,
      best2 + length,
      whole.modifiedEnd,
    );
  }
}

/// The steps of all rounds of a search in one direction. The last diagonal on the
/// side of [_length] is the first of a round.
class _Steps(final int _length) {
  Uint8List _steps = Uint8List(64);
  final List<int> _starts = [];
  int _count = 0;

  /// Makes room for a round with at most [round] + 1 steps.
  void addRound(int round) {
    if (_count + round >= _steps.length) {
      _steps = Uint8List(2 * (_count + round))..setAll(0, _steps);
    }
    _starts.add(_count);
  }

  void add({required bool isDeletion}) => _steps[_count++] = isDeletion ? 1 : 0;

  /// The steps, 1 for a deletion and 0 for an insertion, of the way that is on
  /// the diagonal [k] after [rounds]. A deletion came from the diagonal
  /// k - [direction].
  Uint8List wayTo(int rounds, int k, {required int direction}) {
    final way = Uint8List(rounds);
    for (var round = rounds; round > 0; round--) {
      final first = -LcsDiff._bound(round, _length);
      final step = _steps[_starts[round - 1] + ((k - first) >> 1)];
      way[round - 1] = step;
      k += step == 1 ? -direction : direction;
    }
    return way;
  }
}
