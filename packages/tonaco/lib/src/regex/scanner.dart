import 'dart:math' as math;
import 'dart:typed_data';

import 'expression.dart';
import 'machine.dart';
import 'next_mask.dart';

/// The line in which scanners look for matches, one line after the other.
class ScannedLine {
  final _machine = Machine();
  String _text = '';
  int _number = _lastNumber;
  int _stepsLeft = 0;

  /// The expressions that needed too many steps in this line.
  final Set<Expression> _givenUp = Set.identity();

  /// A run of characters of a word or of blanks, as far as it is known: where it
  /// goes from and to, and what stands behind it. Each search in it needs this,
  /// so that none looks for its end once more.
  int _runStart = 0;
  int _runEnd = 0;
  int _behindRun = 0;
  NextMask? _present;

  /// Different for each line of each [ScannedLine].
  static int _lastNumber = 0;

  String get text => _text;

  /// Begins with [text], for which all scanners together have [steps] steps.
  void start(String text, {int steps = Machine.defaultSteps}) {
    _text = text;
    _number = ++_lastNumber;
    _present = null;
    _stepsLeft = steps;
    _givenUp.clear();
    _runStart = _runEnd = 0;
    _machine.setText(text);
  }

  /// Whether the scanners have made all steps that the line has. From then on
  /// they find nothing.
  bool get isGivenUp => _stepsLeft <= 0;

  /// The most steps for one expression at one place, as many as VS Code gives it.
  /// One that needs more is left out in the rest of the line.
  static const _stepsAtPlace = 10000000;

  MatchResult _matchAt(
    Expression expression,
    int at,
    int start,
    SearchOptions options,
  ) {
    final steps = math.min(_stepsLeft, _stepsAtPlace);
    _machine.stepsLeft = steps;
    final result = _machine.matchAt(expression.program, at, start, options);
    _stepsLeft -= steps - _machine.stepsLeft;
    if (result == .gaveUp) _givenUp.add(expression);
    return result;
  }

  /// Whether it is worth to try [expression] at a place of this line.
  bool _canHave(Expression expression) =>
      expression.isPossibleIn(_number, _characters) &&
      (_givenUp.isEmpty || !_givenUp.contains(expression));

  /// Finds the end of the run of [kind] that has the place [at].
  void _findRun(int at, int kind) {
    final text = _machine.units;
    var end = at;
    int unit;
    do {
      end++;
      unit = text[end];
    } while (end != _runStart && unit < 128 && _runs[unit] == kind);
    _stepsLeft -= end - at;
    if (end == _runStart && unit < 128 && _runs[unit] == kind) {
      // What is known of it goes on from here.
      _runStart = at;
      return;
    }
    _runStart = at;
    _runEnd = end;
    _behindRun = unit < 128 ? unit : (end < _machine.length ? 128 : 129);
  }

  NextMask get _characters => _present ??= _machine.characters;
}

/// What a [Scanner] has found: which of its expressions matches, and where.
class ScanMatch(
  final int index,

  /// The start and the end of the whole match and of each group, one after the
  /// other. Both are -1 for a group that has not matched.
  final Int32List places,
) {
  int get start => places[0];
  int get end => places[1];

  int get groupCount => places.length >> 1;

  int startOf(int group) => places[group * 2];
  int endOf(int group) => places[group * 2 + 1];
}

/// Finds which of several expressions matches first in a line.
///
/// Of those that match at the same place it is the first one. It goes over the
/// line from the left, and tables say which expressions can match at a place: by the
/// character there, by what is before it, and in a word or in blanks by what
/// stands behind them. They are filled when a line needs them.
class Scanner(final List<Expression> _expressions) {
  /// For each [Place], and then for each at the start of a search.
  final List<_Table?> _tables = List.filled(Place.values.length * 2, null);

  late final bool _looksBackAtStart = _expressions.any(
    (expression) => expression.looksBackAtStart,
  );

  /// Where the last match was tried. With `\K` it starts elsewhere.
  int _triedAt = 0;

  // The first match behind the start of a search. It is the same for all searches
  // that begin between there and the match.
  int _line = -1;
  bool _isTextStart = false;
  bool _isTextEnd = false;
  int _from = 0;
  int _behindAt = 0;
  ScanMatch? _behind;

  /// The first match in [line] at [start] or behind it.
  ScanMatch? find(
    ScannedLine line,
    int start, [
    SearchOptions options = const SearchOptions(),
  ]) {
    final length = line._machine.length;
    if (start < 0) start = 0;
    if (start > length || line.isGivenUp) return null;
    final atStart = _search(line, start, start, start, options);
    if (atStart != null || start == length) return atStart;

    if (_line == line._number &&
        _from <= start &&
        _isTextStart == options.isTextStart &&
        _isTextEnd == options.isTextEnd &&
        !_looksBackAtStart &&
        (_behind == null || _behindAt > start)) {
      return _behind;
    }
    _behind = _search(line, start + 1, length, start, options);
    _behindAt = _triedAt;
    _line = line._number;
    _from = start;
    _isTextStart = options.isTextStart;
    _isTextEnd = options.isTextEnd;
    return _behind;
  }

  /// Tries the places from [first] to [last] in a search from [start].
  ScanMatch? _search(
    ScannedLine line,
    int first,
    int last,
    int start,
    SearchOptions options,
  ) {
    final machine = line._machine;
    final text = machine.units;
    final length = machine.length;
    final tables = _tables;
    final isWord = _isWord;
    final runs = _runs;
    final firstTable = first == start ? Place.values.length : 0;

    var before = first > 0 ? text[first - 1] : 0x0a;
    for (var at = first; at <= last; at++) {
      // Behind the text is a unit that is not in ASCII.
      final unit = text[at];
      final Place place;
      if (before == 0x0a) {
        place = .lineStart;
      } else if (before < 128 &&
          unit < 128 &&
          isWord[before] & isWord[unit] != 0) {
        place = .inWord;
      } else {
        place = .elsewhere;
        if (unit & 0xfc00 == 0xdc00 &&
            before & 0xfc00 == 0xd800 &&
            at != start) {
          before = unit;
          continue;
        }
      }
      before = unit;

      final kind = unit < 128 ? unit : (at < length ? 128 : 129);
      final table = tables[firstTable + place.index] ??= _Table(
        _expressions,
        place,
        isStart: firstTable > 0,
      );
      final Uint16List candidates;
      final run = kind < 128 ? runs[kind] : _Run.none;
      if (run == _Run.none) {
        candidates = table.at(kind);
      } else {
        if (at >= line._runEnd || at < line._runStart) line._findRun(at, run);
        candidates = table.before(kind, line._behindRun);
      }

      for (var i = 0; i < candidates.length; i++) {
        final index = candidates[i];
        final expression = _expressions[index];
        if (!line._canHave(expression)) continue;
        switch (line._matchAt(expression, at, start, options)) {
          case .failed:
            continue;
          case .matched:
            _triedAt = at;
            line._stepsLeft -= at - first;
            return ScanMatch(index, machine.places(expression.program));
          case .gaveUp:
            if (line.isGivenUp) return null;
        }
      }
    }
    line._stepsLeft -= last - first + 1;
    return null;
  }

  static final _isWord = kWordMask.toBytes();
}

/// The kind of run that each character of ASCII belongs to.
final _runs = Uint8List.fromList([
  for (var kind = 0; kind < NextKind.count; kind++)
    kWordMask.has(kind)
        ? _Run.word
        : (kBlankMask.has(kind) ? _Run.blanks : _Run.none),
]);

/// Of what a run of characters is, behind which a scanner looks.
abstract final class _Run {
  static const none = 0;
  static const word = 1;
  static const blanks = 2;
}

/// Which of [_all] can match at a [_place], by what stands there.
class _Table(
  final List<Expression> _all,
  final Place _place, {
  required final bool _isStart,
}) {
  /// For each [NextKind], without a look at what is behind a run.
  final List<Uint16List?> _byKind = List.filled(NextKind.count, null);

  /// For each [NextKind] in a word or in blanks, for each one behind the run.
  final List<List<Uint16List?>?> _byRun = List.filled(NextKind.count, null);

  /// Those that can match where [_place] is.
  late final List<int> _here = [
    for (final (index, expression) in _all.indexed)
      if (expression.canMatchAt(_place, isStart: _isStart)) index,
  ];

  Uint16List at(int kind) => _byKind[kind] ??= _only(
    _here,
    (expression) => expression.first.has(kind),
  );

  Uint16List before(int kind, int behind) =>
      (_byRun[kind] ??= List.filled(NextKind.count, null))[behind] ??= _only(
        at(kind),
        kWordMask.has(kind)
            ? (expression) => expression.behindWord.has(behind)
            : (expression) => expression.behindBlanks.has(behind),
      );

  Uint16List _only(List<int> indices, bool Function(Expression) isWanted) {
    final result = [
      for (final index in indices)
        if (isWanted(_all[index])) index,
    ];
    return result.isEmpty ? _none : Uint16List.fromList(result);
  }

  static final _none = Uint16List(0);
}
