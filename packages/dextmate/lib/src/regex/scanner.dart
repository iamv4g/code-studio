import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'expression.dart';
import 'machine.dart';
import 'next_mask.dart';

/// The line in which scanners look for matches, one line after the other.
class ScannedLine {
  final _machine = Machine();
  String _text = '';
  int _number = _lastNumber;

  /// The [_number] of the whole line, for what does not depend on its end.
  int _wholeNumber = _lastNumber;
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
    _number = _wholeNumber = ++_lastNumber;
    _stepsLeft = steps;
    _givenUp.clear();
    _forgetRun();
    _machine.setText(text);
    _present = _machine.characters;
  }

  void _forgetRun() => _runStart = _runEnd = 0;

  /// Runs [body] while the line ends at [end] for all scanners. The steps are
  /// those of the whole line.
  void cutAt(int end, void Function() body) {
    spend(stepsOfCut);
    final length = _machine.length;
    final number = _number;
    final (runStart, runEnd, behindRun) = (_runStart, _runEnd, _behindRun);
    final unit = _machine.shorten(end);
    _number = ++_lastNumber;
    _forgetRun();
    try {
      body();
    } finally {
      _machine.lengthen(length, unit);
      _number = number;
      // Without this it would be looked for again after each part.
      _runStart = runStart;
      _runEnd = runEnd;
      _behindRun = behindRun;
    }
  }

  /// What a part costs besides its searches, in about the same time as so many
  /// steps. Parts can have parts of the same length, twice as many each time.
  static const stepsOfCut = 100;

  /// Counts work that is not a search, which takes about as long as so many [steps].
  void spend(int steps) => _stepsLeft -= steps;

  /// Leaves the rest of the line without a match.
  void giveUp() => _stepsLeft = 0;

  /// Whether the scanners have made all steps that the line has. From then on
  /// they find nothing.
  bool get isGivenUp => _stepsLeft <= 0;

  /// The steps that are left for the rest of the line. It is below 0 when the last
  /// ones were more than there were.
  int get stepsLeft => _stepsLeft;

  /// The most steps for one expression at one place, as many as VS Code gives it.
  /// One that needs more is left out in the rest of the line.
  static const stepsAtPlace = 10000000;

  MatchResult _matchAt(
    Expression expression,
    int at,
    int start,
    SearchOptions options,
  ) {
    final steps = math.min(_stepsLeft, stepsAtPlace);
    _machine.stepsLeft = steps;
    final result = _machine.matchAt(expression.program, at, start, options);
    _stepsLeft -= steps - _machine.stepsLeft;
    if (result == .gaveUp) _givenUp.add(expression);
    return result;
  }

  /// Whether it is worth to try [expression] at a place of this line.
  bool _canHave(Expression expression) =>
      expression.isPossibleIn(_wholeNumber, _characters) &&
      (_givenUp.isEmpty || !_givenUp.contains(expression));

  /// Finds the end of the run of [kind] that has the place [at].
  void _findRun(int at, int kind) {
    final text = _machine.units;
    final length = _machine.length;
    var end = at;
    int next;
    do {
      end++;
      next = Machine.kindAt(text, end, length);
    } while (end != _runStart && _runs[next] == kind);
    spend(end - at);
    _runStart = at;
    // Otherwise it has come to the run that is known, which goes on from there.
    if (_runs[next] != kind) {
      _runEnd = end;
      _behindRun = next;
    }
  }

  /// Those of the whole line, once it was asked for at its full length. For a part
  /// they are more than there are, which only means a try for nothing.
  NextMask get _characters => _present!;
}

/// What a [Scanner] has found: which of its expressions matches, and where.
class ScanMatch(
  final int index,

  /// The start and the end of the whole match and of each group, one after the
  /// other. Both are -1 for a group that has not matched.
  final Int32List places,

  /// Where it was tried. With `\K` it starts elsewhere.
  final int _triedAt,
) {
  int get start => places[0];
  int get end => places[1];

  int get groupCount => places.length >> 1;

  int startOf(int group) => places[group * 2];
  int endOf(int group) => places[group * 2 + 1];

  /// What [group] has of [text], in which this match was found. A group that has
  /// not matched has nothing.
  String textOf(int group, String text) {
    final start = startOf(group);
    return start < 0 ? '' : text.substring(start, endOf(group));
  }
}

/// The first match behind [_from] in a line, or null if there is none. It is the
/// same for all searches that begin between there and the match.
class _Behind(
  final ScanMatch? match,
  final int _line,
  final int _from,
  final SearchOptions _options,
) {
  bool isFor(ScannedLine line, int start, SearchOptions options) =>
      _line == line._number &&
      _from <= start &&
      _options.isTextStart == options.isTextStart &&
      _options.isTextEnd == options.isTextEnd &&
      (match == null || match!._triedAt > start);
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

  /// What the last search behind its start has found.
  _Behind? _behind;

  /// How many lists the tables have for what is behind a run. Those of a large grammar
  /// can take more than half of the memory of its tables.
  @visibleForTesting
  int get listsBehindRuns => {
    for (final table in _tables)
      if (table != null) ...table._byRun.nonNulls,
  }.length;

  /// The first match in [line] at [start] or behind it.
  ScanMatch? find(
    ScannedLine line,
    int start, [
    SearchOptions options = const SearchOptions(),
  ]) {
    final length = line._machine.length;
    start = math.max(start, 0);
    if (start > length || line.isGivenUp) return null;
    final atStart = _search(line, start, start, start, options);
    if (atStart != null || start == length) return atStart;

    if (_behind case final behind?
        when !_looksBackAtStart &&
            behind.isFor(line, start, options) &&
            !_hasGivenUp(behind.match, line)) {
      return behind.match;
    }
    final match = _search(line, start + 1, length, start, options);
    _behind = _Behind(match, line._number, start, options);
    return match;
  }

  /// Whether the expression of [match] has needed too many steps since.
  bool _hasGivenUp(ScanMatch? match, ScannedLine line) =>
      match != null && line._givenUp.contains(_expressions[match.index]);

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
    final isStart = first == start;
    final firstTable = isStart ? Place.values.length : 0;

    var before = first == 0 ? 0x0a : Machine.kindAt(text, first - 1, length);
    for (var at = first; at <= last; at++) {
      final kind = Machine.kindAt(text, at, length);
      final Place place;
      if (before == 0x0a) {
        place = .lineStart;
      } else if (isWord[before] & isWord[kind] != 0) {
        place = .inWord;
      } else {
        place = .elsewhere;
      }
      before = kind;
      if (machine.isInPair(at, start)) continue;

      final table = tables[firstTable + place.index] ??= _Table(
        _expressions,
        place,
        isStart: isStart,
      );
      final Uint16List candidates;
      final run = runs[kind];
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
            line._stepsLeft -= at - first;
            return ScanMatch(index, machine.places(expression.program), at);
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
final _runs = Uint8List.fromList(
  List.generate(
    NextKind.count,
    (kind) => kWordMask.has(kind)
        ? _Run.word
        : (kBlankMask.has(kind) ? _Run.blanks : _Run.none),
  ),
);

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

  /// For each [NextKind] in a word or in blanks, for each one behind the run. Most
  /// letters have the same expressions, and then also the same list here.
  final List<List<Uint16List?>?> _byRun = List.filled(NextKind.count, null);

  /// Those that can match where [_place] is.
  late final List<int> _here = [
    for (final (index, expression) in _all.indexed)
      if (expression.canMatchAt(_place, isStart: _isStart)) index,
  ];

  Uint16List at(int kind) => _byKind[kind] ??= _known(
    _only(_here, (expression) => expression.first.has(kind)),
  );

  Uint16List before(int kind, int behind) =>
      (_byRun[kind] ??= _behind(kind))[behind] ??= _only(
        at(kind),
        kWordMask.has(kind)
            ? (expression) => expression.behindWord.has(behind)
            : (expression) => expression.behindBlanks.has(behind),
      );

  /// The list that another kind has already if it is the same as [indices].
  Uint16List _known(Uint16List indices) {
    for (final known in _byKind) {
      if (known == null || known.length != indices.length) continue;
      var i = 0;
      while (i < indices.length && known[i] == indices[i]) {
        i++;
      }
      if (i == indices.length) return known;
    }
    return indices;
  }

  List<Uint16List?> _behind(int kind) {
    final here = at(kind);
    if (here.isEmpty) return _noneBehind;
    for (final (other, known) in _byRun.indexed) {
      if (known != null &&
          identical(_byKind[other], here) &&
          _runs[other] == _runs[kind]) {
        return known;
      }
    }
    return List.filled(NextKind.count, null);
  }

  Uint16List _only(List<int> indices, bool Function(Expression) isWanted) {
    final result = [
      for (final index in indices)
        if (isWanted(_all[index])) index,
    ];
    return result.isEmpty ? _none : Uint16List.fromList(result);
  }

  static final _none = Uint16List.fromList(const []);
  static final _noneBehind = List.filled(NextKind.count, _none);
}
