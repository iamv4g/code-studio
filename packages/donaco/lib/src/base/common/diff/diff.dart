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
    return isAt(start) || isAt(start - 1) || isAt(end - 1) || isAt(end);
  }

  static final _whitespace = RegExp(r'^\s*$');
}

/// How many rounds [LcsDiff] keeps its steps for. When the ways meet later, it
/// divides the sequences at the point where they meet. So it does in every round
/// when the ways have passed each other.
const _kKeptRounds = 1448;

/// For how many diagonals [LcsDiff] has room at first. The room doubles.
const _kFirstRoom = 32;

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
  /// way there. How far it came means nothing when that number is 0.
  final bool Function(int furthestOriginalIndex, int matchLengthOfLongest)?
  _continueProcessing,
}) {
  late List<DiffChange> _changes;

  DiffResult computeDiff({required bool pretty}) {
    _changes = [];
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
    var forward = Int32List(_kFirstRoom);
    var reverse = Int32List(_kFirstRoom);
    var middle = _kFirstRoom ~/ 2;
    reverse[middle] = length1;
    final forwardSteps = _Steps(length2, 0, 0, 1);
    final reverseSteps = _Steps(length1, length1, delta, -1);

    for (var round = 1; ; round++) {
      if (round + 1 >= middle) {
        forward = _withMoreRoom(forward);
        reverse = _withMoreRoom(reverse);
        middle *= 2;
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
          forwardSteps.add(x, isDeletion: isDeletion);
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
            _addWay(part, forwardSteps.changesTo(round, k).reversed);
            _addWay(part, reverseSteps.changesTo(round - 1, k - delta));
            return true;
          }
        }
      }

      // Check to see if we should be quitting early, before moving on to the next
      // iteration.
      final matchLength = (furthestX + furthestY - round) ~/ 2;
      if (_continueProcessing case final continueProcessing?
          when !continueProcessing(start1 + furthestX - 1, matchLength)) {
        if (isKept) {
          _addWay(
            part,
            forwardSteps.changesTo(round, furthestX - furthestY).reversed,
          );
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
          reverseSteps.add(x, isDeletion: isDeletion);
        }

        if (delta.isEven && (k + delta).abs() <= round) {
          final other = forward[middle + k + delta];
          if (x <= other) {
            if (firstX < other || !isKept) {
              return _divide(part, x, y);
            }
            _addWay(part, forwardSteps.changesTo(round, k + delta).reversed);
            _addWay(part, reverseSteps.changesTo(round, k));
            return true;
          }
        }
      }
    }
  }

  /// [points] with twice the room, and with the middle still in the middle.
  static Int32List _withMoreRoom(Int32List points) =>
      Int32List(2 * points.length)..setAll(points.length ~/ 2, points);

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

  /// Adds [changes], which are counted from the start of [part].
  void _addWay(DiffChange part, Iterable<DiffChange> changes) {
    for (final change in changes) {
      _add(
        DiffChange(
          part.originalStart + change.originalStart,
          change.originalLength,
          part.modifiedStart + change.modifiedStart,
          change.modifiedLength,
        ),
      );
    }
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
    // Shift all the changes down first. The first one begins at the first
    // elements that differ, and so cannot move.
    for (var i = 1; i < _changes.length; i++) {
      _changes[i] = _shiftDown(
        _changes[i],
        _changes.elementAtOrNull(i + 1)?.originalStart ??
            _original.elements.length,
      );
      if (_joinWithNext(i)) {
        i--;
      }
    }

    // Shift changes back up until we hit empty or whitespace-only lines
    for (var i = _changes.length - 1; i >= 0; i--) {
      if (i == _changes.length) {
        // The last two were joined. Upstream would throw, but no input is known
        // that comes here.
        continue;
      }
      _changes[i] = _shiftUp(
        _changes[i],
        i == 0 ? 0 : _changes[i - 1].originalEnd,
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

  /// Shifts [change] down as far as it can go, and not beyond [originalStop].
  /// The modified sequence has as many elements up to there.
  DiffChange _shiftDown(DiffChange change, int originalStop) {
    final original = _original.elements;
    final modified = _modified.elements;
    var DiffChange(:originalStart, :originalEnd, :modifiedStart, :modifiedEnd) =
        change;
    while (originalEnd < originalStop &&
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

  /// Shifts [change] up to the best place, and not beyond [originalStop], where
  /// the change before it ends. The modified sequence has as many elements up to
  /// there.
  DiffChange _shiftUp(DiffChange change, int originalStop) {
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
    final max = originalStart - originalStop;
    for (var delta = 1; delta <= max; delta++) {
      if (originalStart != originalEnd &&
          original[originalStart - delta] != original[originalEnd - delta]) {
        break;
      }
      if (modifiedStart != modifiedEnd &&
          modified[modifiedStart - delta] != modified[modifiedEnd - delta]) {
        break;
      }
      if (delta == max) {
        // Nothing is better than to meet the change before it, or the start.
        return shifted(delta);
      }
      final score = _boundaryScore(shifted(delta));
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

/// The points and steps of all rounds of a search in one direction.
class _Steps(
  /// The length of the sequence on the side of the first diagonal of a round.
  final int _length,

  /// Where the search starts.
  final int _startX,

  /// The diagonal on which it starts. The others are counted from it.
  final int _startDiagonal,

  /// 1 from the start to the end, and -1 from the end to the start.
  final int _direction,
) {
  /// For each diagonal of each round twice the x of its point, and one more when
  /// the last step was a deletion.
  Int32List _points = Int32List(64);
  int _count = 0;

  /// Where each round starts in [_points].
  final List<int> _starts = [];

  /// Makes room for a round with at most [round] + 1 points.
  void addRound(int round) {
    if (_count + round >= _points.length) {
      _points = Int32List(2 * _points.length)..setAll(0, _points);
    }
    _starts.add(_count);
  }

  void add(int x, {required bool isDeletion}) =>
      _points[_count++] = 2 * x + (isDeletion ? 1 : 0);

  /// The changes on the way to the diagonal [k], on which it is after [rounds].
  /// The last one comes first. A way that leaves the sequences is never asked for,
  /// so that no x on it is negative.
  List<DiffChange> changesTo(int rounds, int k) {
    final changes = <DiffChange>[];
    if (rounds == 0) {
      return changes;
    }

    // The end of the change to which the step of the round belongs.
    int? endX;
    late int endY;
    void addFrom(int x, int y) => changes.add(
      _direction == 1
          ? .between(x, endX!, y, endY)
          : .between(endX!, x, endY, y),
    );

    var point = _pointAt(rounds, k);
    for (var round = rounds; round > 0; round--) {
      final x = point >> 1;
      final isDeletion = point.isOdd;
      final diagonal = _startDiagonal + k;
      k += isDeletion ? -_direction : _direction;
      point = round == 1 ? 2 * _startX : _pointAt(round - 1, k);
      final stepX = (point >> 1) + (isDeletion ? _direction : 0);
      // Equal elements lie between the step and the point.
      if (endX == null || stepX != x) {
        if (endX != null) {
          addFrom(x, x - diagonal);
        }
        endX = stepX;
        endY = stepX - diagonal;
      }
    }
    addFrom(_startX, _startX - _startDiagonal);
    return changes;
  }

  int _pointAt(int round, int k) =>
      _points[_starts[round - 1] + ((k + LcsDiff._bound(round, _length)) >> 1)];
}
