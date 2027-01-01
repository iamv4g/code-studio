import 'dart:async';
import 'dart:math';

import 'package:meta/meta.dart';

import '../../../../base/common/async.dart';
import '../../../../base/common/errors.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/commands/replace_command.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/editor_common.dart';
import '../../../common/model.dart';
import '../../../common/model/search_budget.dart';
import '../../../common/model/text_model_search.dart';
import 'expression_search.dart';
import 'find_decorations.dart';
import 'find_state.dart';
import 'replace_all_command.dart';
import 'replace_pattern.dart';

/// Finds what [_state] says in the text of [_editor], marks it, goes from one match to
/// the next and replaces them. It searches again after each change of the text.
///
/// The editor has a text as long as this is there.
///
/// [scopes] are those of the model before this one, which have moved with the text. Without
/// them it takes those of the state.
class FindModel(
  final CodeEditor _editor,
  final FindReplaceState _state, {
  List<Range>? scopes,
}) extends Disposable {
  late final FindDecorations _decorations;

  /// Waits for the end of an edit that goes on, such as typing.
  late final RunOnceScheduler _searchAfterEdit;

  /// Waits a little longer in a text that takes long, and then does the search of
  /// [_LateSearch].
  Timer? _searchInLargeText;
  _LateSearch? _lateSearch;

  /// What runs beside the editor, for an expression that can take long.
  IRunningSearch? _running;

  /// Waits until the user is told of [_running], and then until it has to end.
  Timer? _runningTimer;

  /// Such a search is not worth a word if it is done before. The old marks stay so long.
  static const _quietTime = Duration(milliseconds: 100);

  /// VS Code would search on, and the window would stand still.
  static const _maxTime = Duration(seconds: 10);

  /// No search holds up the user for longer.
  @visibleForTesting
  static Duration maxTimeInEditor = const Duration(milliseconds: 30);

  /// The last search that took longer than that, with the length of its text. It is not
  /// tried again after each edit.
  ((String, bool, String?), int)? _tooLongInEditor;

  /// What the user wants meanwhile, such as the next match.
  void Function()? _whenDone;

  /// Whether the cursor may go to the first match after [_running].
  bool _movesWhenDone = false;

  /// All that [_running] has found, as long as the text is the same.
  FoundPlaces? _places;

  bool _ignoresContentChanges = false;
  bool _isDisposed = false;

  this {
    _decorations = registerDisposable(FindDecorations(_editor));
    _searchAfterEdit = registerDisposable(
      RunOnceScheduler(_search, const Duration(milliseconds: 100)),
    );
    registerDisposable(
      _editor.onDidChangeCursor.listen((event) {
        if (event.reason case .explicit || .undo || .redo) {
          _decorations.setStartPosition(_editor.position);
        }
        _forgetWishes();
      }),
    );
    registerDisposable(
      _editor.onDidChangeWidgetFocus.listen((hasFocus) {
        if (!hasFocus) _forgetWishes();
      }),
    );
    registerDisposable(
      _editor.onDidChangeContent.listen((_) {
        _stop();
        _places = null;
        if (_ignoresContentChanges) return;
        // The marks are gone with the old text, if nobody has searched since.
        final isStale = _decorations.isStale;
        if (isStale) _decorations.reset();
        _decorations.setStartPosition(_editor.position);
        // Each letter would keep the processor busy for as long again.
        if (_state.status != .tookTooLong || isStale) {
          _searchAfterEdit.schedule();
        }
        if (isStale) _forgetScopes();
      }),
    );
    registerDisposable(_state.onDidChange.listen(_onStateChanged));
    _search(scopes: scopes ?? _state.searchScope, areScopesNew: scopes == null);
  }

  /// The parts of the text to search in, where they are now. Empty means all of it, and
  /// null that they are still those of the state.
  List<Range>? get scopes => _lateSearch?.scopes != null
      ? null
      : _decorations.isStale
      ? []
      : _decorations.findScopes;

  @override
  void dispose() {
    _isDisposed = true;
    _searchInLargeText?.cancel();
    _stop();
    _places = null;
    if (_state.status != .done) {
      _state.changeMatchInfo(matchesPosition: 0, matchesCount: 0);
    }
    super.dispose();
  }

  void _onStateChanged(FindReplaceStateChangedEvent event) {
    // The user goes on with something else, such as the replacement.
    if (event.has(.replaceString) || event.has(.preserveCase)) forgetWish();
    if (!event.parts.any(
      const {
        ...{FindStatePart.searchString, FindStatePart.isReplaceRevealed},
        ...{FindStatePart.isRegex, FindStatePart.wholeWord},
        ...{FindStatePart.matchCase, FindStatePart.searchScope},
      }.contains,
    )) {
      return;
    }
    final scopes = event.has(.searchScope) ? _state.searchScope : null;
    _stop();
    if (_editor.text.isTooLargeForSyncing) {
      final waiting = _lateSearch;
      _lateSearch = (
        moveCursor: event.moveCursor || (waiting?.moveCursor ?? false),
        scopes: scopes ?? waiting?.scopes,
      );
      _searchInLargeText?.cancel();
      _searchInLargeText = Timer(
        const Duration(milliseconds: 240),
        _doLateSearch,
      );
    } else {
      _search(moveCursor: event.moveCursor, scopes: scopes);
    }
  }

  void _doLateSearch() {
    _searchInLargeText?.cancel();
    if (_lateSearch case (:final moveCursor, :final scopes)) {
      _lateSearch = null;
      _search(moveCursor: moveCursor, scopes: scopes);
    }
  }

  /// What was selected is not there any more, and all of the text is searched. The box
  /// should not say something else.
  void _forgetScopes() {
    if (_state.searchScope.isNotEmpty) {
      _state.change(searchScope: const [], moveCursor: false);
    }
  }

  /// Searches in [scopes], or where the last search did.
  void _search({
    bool moveCursor = false,
    List<Range>? scopes,
    bool areScopesNew = true,
  }) {
    if (_isDisposed || !_editor.hasOpenText) return;
    _searchAfterEdit.cancel();
    _stop();
    _places = null;
    final findScopes = _joined([
      for (final scope in scopes ?? _decorations.findScopes)
        scope.startLineNumber == scope.endLineNumber
            ? _editor.text.validateRange(scope)
            : _wholeLinesOf(scope, isNew: scopes != null && areScopesNew),
    ]);

    final matches = _findInEditor(findScopes);
    if (matches != null) {
      _showMatches(matches, findScopes, moveCursor: moveCursor);
      return;
    }
    _decorations.setScopes(findScopes);
    _movesWhenDone = moveCursor;
    _start((found) {
      _places = found;
      _showMatches(
        [
          for (var i = 0; i < min(found.length, kMatchesLimit); i++)
            FindMatch(_rangeOf(found, i), null),
        ],
        findScopes,
        moveCursor: _movesWhenDone,
      );
    }, keepsMarks: false);
  }

  /// Marks [matches], and moves the cursor to the first one if it should.
  void _showMatches(
    List<FindMatch> matches,
    List<Range> findScopes, {
    required bool moveCursor,
  }) {
    if (matches.length > kMatchesLimit) {
      // Each scope can have as many. Those with a mark have to be the first ones.
      matches = matches.sublist(0, kMatchesLimit);
    }
    _decorations.set(matches, findScopes);

    final selection = _editor.selection;
    var position = _decorations.getCurrentMatchesPosition(selection);
    if (position == 0) {
      // The last one before the cursor.
      position = _countBefore(matches, selection);
    }
    _state.changeMatchInfo(
      matchesPosition: position,
      matchesCount: matches.length,
    );

    if (moveCursor && _editor.getOption(.find).cursorMoveOnType) {
      _moveToNextMatch(_decorations.startPosition, isJump: true);
    }
  }

  // region What takes long

  bool get _canSearchBeside =>
      _state.isRegex && _editor.services.expressionSearcher != null;

  /// The matches in [scopes], or null if they have to be looked for beside the editor.
  List<FindMatch>? _findInEditor(List<Range> scopes) {
    if (!_canSearchBeside) return _findMatches(scopes, limit: kMatchesLimit);
    final model = _editor.text;
    final ranges = scopes.isEmpty ? [model.fullModelRange] : scopes;
    var length = 0;
    for (final range in ranges) {
      length += model.getValueLengthInRange(range);
    }
    final search = (_state.searchString, _state.matchCase, _wordSeparators);
    if (_tooLongInEditor case (final last, final lastLength)
        when last == search && 2 * length > lastLength) {
      return null;
    }
    final matches = TextModelSearch(model).findMatchesInTime(
      _searchParams,
      ranges,
      captureMatches: false,
      limitResultCount: kMatchesLimit,
      timeLimit: maxTimeInEditor,
    );
    _tooLongInEditor = matches == null ? (search, length) : null;
    return matches;
  }

  /// Whether a search goes on beside the editor. Nothing is known then.
  bool get isSearching => _running != null;

  /// Runs [action] when the search that goes on is done, unless the user does something
  /// else before. It takes the place of the last one.
  void whenDone(void Function() action) => _whenDone = action;

  /// Whether nothing can be done with the matches, because a search goes on. If it has
  /// just begun, the user does not know it, and [action] is done after it.
  bool _waits(void Function() action) {
    if (!isSearching) return false;
    if (_state.status == .begun) whenDone(action);
    return true;
  }

  /// What [search] finds behind the marks. If it takes too long, it returns null, looks
  /// for all matches beside the editor and does [again] after that.
  T? _findInTime<T>(
    T? Function(SearchBudget? budget) search,
    void Function() again, {
    bool isJump = false,
  }) {
    if (!_canSearchBeside) return search(null);
    final budget = SearchBudget.of(
      _state.searchString,
      matchCase: _state.matchCase,
      limit: maxTimeInEditor,
    );
    if (budget != null) {
      final result = search(budget);
      if (!budget.isOver) return result;
    }
    _findPlaces(again, isJump: isJump);
    return null;
  }

  /// Looks for all matches beside the editor and does [again] after that. The jump to the
  /// first match does not give way to what the user wants meanwhile, which comes after it.
  void _findPlaces(void Function() again, {bool isJump = false}) {
    _movesWhenDone = isJump;
    _start((found) {
      _places = found;
      _tellOnly(.done);
      if (_movesWhenDone) again();
    }, keepsMarks: true);
    if (!isJump) whenDone(again);
  }

  /// Whoever does something else does not wait for it any more.
  void forgetWish() => _whenDone = null;

  /// The user looks elsewhere now, and the cursor should not jump there.
  void _forgetWishes() {
    forgetWish();
    _movesWhenDone = false;
  }

  void _stop() {
    _running?.stop();
    _running = null;
    _runningTimer?.cancel();
    _runningTimer = null;
    _whenDone = null;
  }

  /// Searches again if the last time took too long.
  void searchAgain() {
    if (_state.status == .tookTooLong) _search();
  }

  /// Searches in all of the text, beside the editor. [done] does not come if it takes too
  /// long, or if something else begins before.
  void _start(
    void Function(FoundPlaces found) done, {
    required bool keepsMarks,
    ReplacePattern? replacement,
    int? onlyAt,
  }) {
    final model = _editor.text;
    final running = _editor.services.expressionSearcher!.start(
      ExpressionSearch(
        _searchParams,
        text: model.getValue(),
        scopes: [
          for (final scope in _scopesOrText)
            (
              model.getOffsetAt(scope.startPosition),
              model.getOffsetAt(scope.endPosition),
            ),
        ],
        replacement: replacement,
        preserveCase: _state.preserveCase,
        onlyAt: onlyAt,
      ),
    );
    _running = running;
    switch (_state.status) {
      case .done:
        _tellOnly(.begun);
      case .tookTooLong:
        _tellNothingIsKnown(.searching);
      case .begun || .searching:
    }
    _runningTimer = Timer(_quietTime, () {
      _runningTimer = Timer(_maxTime - _quietTime, _endWithoutResult);
      keepsMarks ? _tellOnly(.searching) : _tellNothingIsKnown(.searching);
    });
    running.result
        .then<void>((found) {
          if (_running != running) return;
          if (found == null) return _endWithoutResult();
          final wish = _whenDone;
          _stop();
          done(found);
          wish?.call();
        })
        .then<void>((_) {}, onError: onUnexpectedError);
  }

  void _endWithoutResult() {
    _stop();
    _tellNothingIsKnown(.tookTooLong);
  }

  /// Leaves the marks and their count.
  void _tellOnly(FindStatus status) => _state.changeMatchInfo(
    matchesPosition: _state.matchesPosition,
    matchesCount: _state.matchesCount,
    status: status,
  );

  void _tellNothingIsKnown(FindStatus status) {
    _decorations.set(const [], _decorations.findScopes);
    _state.changeMatchInfo(matchesPosition: 0, matchesCount: 0, status: status);
  }

  Range _rangeOf(FoundPlaces found, int index) => .fromPositions(
    _editor.text.getPositionAt(found.starts[index]),
    _editor.text.getPositionAt(found.ends[index]),
  );

  // endregion

  /// Returns [scopes] in the order of the text, those that share some of it as one. Its
  /// matches would count twice.
  static List<Range> _joined(List<Range> scopes) {
    final result = <Range>[];
    for (final scope in scopes..sort(Range.compareRangesUsingStarts)) {
      if (result.lastOrNull case final last?
          when last.isIntersecting(scope) ||
              last.containsRange(scope) ||
              scope.containsRange(last)) {
        result.last = last.plusRange(scope);
      } else {
        result.add(scope);
      }
    }
    return result;
  }

  /// The lines of [scope]. If it [isNew], the last one is left out when the scope ends
  /// at its start; later that only says that the line is empty. It can have been set for
  /// a longer text.
  Range _wholeLinesOf(Range scope, {required bool isNew}) {
    final model = _editor.text;
    final last = isNew && scope.endColumn == 1
        ? scope.endLineNumber - 1
        : scope.endLineNumber;
    final end = min(last, model.lineCount);
    return Range(
      min(scope.startLineNumber, end),
      1,
      end,
      model.getLineMaxColumn(end),
    );
  }

  static int _countBefore(List<FindMatch> matches, Range range) {
    var low = 0;
    var high = matches.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (Range.compareRangesUsingStarts(matches[middle].range, range) < 0) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }

  /// All matches in [scopes], or in all of the text if there are none.
  List<FindMatch> _findMatches(
    List<Range> scopes, {
    bool captureMatches = false,
    int limit = _noLimit,
  }) => _editor.text.findMatches(
    _state.searchString,
    searchScope: scopes.isEmpty ? null : scopes,
    isRegex: _state.isRegex,
    matchCase: _state.matchCase,
    wordSeparators: _wordSeparators,
    captureMatches: captureMatches,
    limitResultCount: limit,
  );

  static const _noLimit = 1 << 30;

  SearchParams get _searchParams => .new(
    _state.searchString,
    isRegex: _state.isRegex,
    matchCase: _state.matchCase,
    wordSeparators: _wordSeparators,
  );

  /// Only for whole words.
  String? get _wordSeparators =>
      _state.wholeWord ? _editor.getOption(.wordSeparators) : null;

  /// Does a search that still waits, so that the marks are those of the text.
  void searchNow() {
    _doLateSearch();
    // Who hears of another text before this one can already ask.
    final isStale = _decorations.isStale;
    if (isStale) {
      _decorations.reset();
      _forgetScopes();
    }
    if (isStale || _searchAfterEdit.isScheduled) _search();
  }

  bool get _hasMatches => _state.matchesCount > 0;

  /// Whether there can be more matches than marks.
  bool get _hasMore => _decorations.count >= kMatchesLimit;

  void _setCurrentFindMatch(Range match) {
    _state.changeMatchInfo(
      matchesPosition: _decorations.setCurrentFindMatch(match),
      matchesCount: _decorations.count,
      currentMatch: match,
    );
    _editor
      ..selection = .fromPositions(match.startPosition, match.endPosition)
      ..reveal(match, place: .centerIfOutsideViewport);
  }

  /// Whether a match can only be at one place of a line.
  bool get _usesLineStops =>
      _state.isRegex && _state.searchString.contains(RegExp(r'[\^$]'));

  Position _prevSearchPosition(Position before) {
    final Position(:lineNumber, :column) = before;
    if (!_usesLineStops && column > 1) return Position(lineNumber, column - 1);
    final model = _editor.text;
    final line = lineNumber == 1 ? model.lineCount : lineNumber - 1;
    return Position(line, model.getLineMaxColumn(line));
  }

  Position _nextSearchPosition(Position after) {
    final Position(:lineNumber, :column) = after;
    final model = _editor.text;
    if (!_usesLineStops && column < model.getLineMaxColumn(lineNumber)) {
      return Position(lineNumber, column + 1);
    }
    return Position(lineNumber == model.lineCount ? 1 : lineNumber + 1, 1);
  }

  /// Goes to the match before the cursor.
  void moveToPrevMatch() {
    searchNow();
    if (isSearching) return whenDone(moveToPrevMatch);
    final before = _editor.selection.startPosition;
    if (!_state.canNavigateBack) {
      // Shows the first one again, instead of doing nothing.
      if (_decorations.matchAfterPosition(before) case final match?) {
        _setCurrentFindMatch(match);
      }
      return;
    }
    if (_prevMatch(before, moveToPrevMatch) case final match?) {
      _setCurrentFindMatch(match);
    }
  }

  /// The match before [before]. One that is empty is not where the search begins. See
  /// [_matchBefore].
  Range? _prevMatch(Position before, void Function() again) {
    final match = _matchBefore(before, again);
    return match != null && match.isEmpty && match.startPosition == before
        ? _matchBefore(_prevSearchPosition(before), again)
        : match;
  }

  /// Goes to the match after the cursor.
  void moveToNextMatch() {
    searchNow();
    if (isSearching) return whenDone(moveToNextMatch);
    _moveToNextMatch(_editor.selection.endPosition);
  }

  void _moveToNextMatch(Position after, {bool isJump = false}) {
    if (!_state.canNavigateForward) {
      // Shows the last one again, instead of doing nothing.
      if (_decorations.matchBeforePosition(after) case final match?) {
        _setCurrentFindMatch(match);
      }
      return;
    }
    final match = _nextMatch(
      after,
      () => _moveToNextMatch(after),
      isJump: isJump,
    );
    if (match != null) _setCurrentFindMatch(match);
  }

  /// The match after [after]. One that is empty is not where the search begins. See
  /// [_matchAfter].
  Range? _nextMatch(
    Position after,
    void Function() again, {
    bool isJump = false,
  }) {
    final match = _matchAfter(after, again, isJump: isJump);
    return match != null && match.isEmpty && match.startPosition == after
        ? _matchAfter(_nextSearchPosition(after), again, isJump: isJump)
        : match;
  }

  /// See [FindController.withMatchFrom].
  void withMatchFrom(
    Position position,
    void Function(Range match) action, {
    required bool isNext,
  }) {
    searchNow();
    void again() => withMatchFrom(position, action, isNext: isNext);
    if (_waits(again)) return;
    final match = isNext
        ? _nextMatch(position, again)
        : _prevMatch(position, again);
    if (match != null) action(match);
  }

  /// The first match that begins at [position] or after it, else the first of all.
  ///
  /// Null also if it has to be looked for beside the editor. Then [again] is done.
  Range? _matchAfter(
    Position position,
    void Function() again, {
    bool isJump = false,
  }) {
    final match = _decorations.matchAfterPosition(position);
    if (!_hasMore || match == null || !match.startPosition.isBefore(position)) {
      return match;
    }
    if (_places case final places?) {
      final index = places.countStartsBefore(
        _editor.text.getOffsetAt(position),
      );
      return _rangeOf(places, index == places.length ? 0 : index);
    }
    return _findInTime(
      (budget) => _searchAfter(position, budget: budget)?.range,
      again,
      isJump: isJump,
    );
  }

  /// The last match that ends before [position] or there, else the last of all.
  Range? _matchBefore(Position position, void Function() again) {
    final match = _decorations.matchBeforePosition(position);
    if (match == null ||
        !_hasMore ||
        match != _decorations.getDecorationRangeAt(_decorations.count - 1)) {
      return match;
    }
    // Before the first one comes the last one of the text.
    final end = position.isBefore(match.endPosition)
        ? _editor.text.fullModelRange.endPosition
        : position;
    if (_places case final places?) {
      // One at least: the last one with a mark.
      final count = places.countEndsUpTo(_editor.text.getOffsetAt(end));
      return _rangeOf(places, count - 1);
    }
    return _findInTime((budget) => _searchBefore(end, match, budget), again);
  }

  /// The parts of the text to search in, in their order.
  List<Range> get _scopesOrText => switch (_decorations.findScopes) {
    [] => [_editor.text.fullModelRange],
    final scopes => scopes..sort(Range.compareRangesUsingStarts),
  };

  /// The matches of [scope] from [start] on, as they come.
  Iterable<FindMatch> _matchesFrom(
    Range scope,
    Position start, {
    bool captureMatches = false,
    SearchBudget? budget,
  }) => TextModelSearch(_editor.text).findMatchesFrom(
    _searchParams,
    scope,
    start,
    captureMatches: captureMatches,
    budget: budget,
  );

  /// The last match that ends before [position] or there, and is not before [lastMark].
  /// Nothing it returns counts when the [budget] is over.
  Range? _searchBefore(
    Position position,
    Range lastMark,
    SearchBudget? budget,
  ) {
    final model = _editor.text;
    final first = lastMark.startPosition;
    // An expression over line breaks has to be followed from the last mark on.
    final isMultiLine =
        _state.isRegex && isMultilineRegexSource(_state.searchString) ||
        _state.searchString.contains('\n');
    Range? lastFrom(Range scope, Position start) =>
        _matchesFrom(scope, start, budget: budget)
            .map((match) => match.range)
            .takeWhile((match) => !position.isBefore(match.endPosition))
            .lastOrNull;

    for (final scope in _scopesOrText.reversed) {
      if (position.isBefore(scope.startPosition)) continue;
      if (scope.endPosition.isBefore(first)) return null;
      final start = scope.startPosition.isBefore(first)
          ? first
          : scope.startPosition;
      if (isMultiLine) {
        if (lastFrom(scope, start) case final match?) return match;
        continue;
      }
      for (
        var line = min(position.lineNumber, scope.endLineNumber);
        line >= start.lineNumber;
        line--
      ) {
        if (budget != null && budget.isOver) return null;
        final inLine = scope.intersectRanges(
          Range(line, 1, line, model.getLineMaxColumn(line)),
        );
        if (inLine == null) continue;
        if (lastFrom(inLine, inLine.startPosition) case final match?) {
          return match;
        }
      }
    }
    return null;
  }

  /// Like [_matchAfter], but looks in the text. Nothing it returns counts when the
  /// [budget] is over.
  FindMatch? _searchAfter(
    Position position, {
    bool captureMatches = false,
    SearchBudget? budget,
  }) {
    final scopes = _scopesOrText;
    FindMatch? firstFrom(Range scope, Position start) => _matchesFrom(
      scope,
      start,
      captureMatches: captureMatches,
      budget: budget,
    ).firstOrNull;

    for (final scope in scopes) {
      if (scope.endPosition.isBefore(position)) continue;
      final start = position.isBefore(scope.startPosition)
          ? scope.startPosition
          : position;
      if (firstFrom(scope, start) case final match?) return match;
    }
    for (final scope in scopes) {
      if (firstFrom(scope, scope.startPosition) case final match?) return match;
    }
    return null;
  }

  /// Moves to match [index], beginning with 0.
  void moveToMatch(int index) {
    searchNow();
    if (isSearching) return whenDone(() => moveToMatch(index));
    if (_decorations.getDecorationRangeAt(index) case final match?) {
      _setCurrentFindMatch(match);
    }
  }

  ReplacePattern get _replacePattern => _state.isRegex
      ? parseReplaceString(_state.replaceString)
      : .fromStaticValue(_state.replaceString);

  /// Replaces the match that is selected and goes to the next one. If none is selected,
  /// goes to the next one only.
  void replace() {
    searchNow();
    if (_waits(replace) || !_hasMatches) return;
    final selection = _editor.selection;
    final start = selection.startPosition;
    final places = _places;
    final match = places != null
        ? FindMatch(_matchAfter(start, replace)!, null)
        : _findInTime(
            (budget) =>
                _searchAfter(start, captureMatches: true, budget: budget),
            replace,
          );
    if (match == null) return;
    if (!selection.equalsRange(match.range)) {
      _decorations.setStartPosition(_editor.position);
      _setCurrentFindMatch(match.range);
      return;
    }
    final pattern = _replacePattern;
    if (places == null || !_needsGroups(pattern)) {
      _replaceWith(
        pattern.buildReplaceString(
          match.matches,
          preserveCase: _state.preserveCase,
        ),
      );
      return;
    }
    _start(
      (found) {
        _tellOnly(.done);
        if (found.replacements case [final text]
            when _editor.selection == selection) {
          _replaceWith(text);
        }
      },
      keepsMarks: true,
      replacement: pattern,
      onlyAt: _editor.text.getOffsetAt(start),
    );
  }

  void _replaceWith(String text) {
    _execute('replace', ReplaceCommand(_editor.selection, text));
    _decorations.setStartPosition(_editor.selection.endPosition);
    _search(moveCursor: true);
  }

  bool _needsGroups(ReplacePattern pattern) =>
      pattern.hasReplacementPatterns || _state.preserveCase;

  /// Replaces all matches, also those without a mark.
  void replaceAll() {
    searchNow();
    if (_waits(replaceAll) || !_hasMatches) return;
    final pattern = _replacePattern;
    final needsGroups = _needsGroups(pattern);
    final preserveCase = _state.preserveCase;
    final places = _places;
    final matches = places == null
        ? _findAllInEditor(captureMatches: needsGroups)
        : null;
    if (matches != null) {
      _replaceEach([
        for (final FindMatch(:range, :matches) in matches)
          (
            range: range,
            text: pattern.buildReplaceString(
              matches,
              preserveCase: preserveCase,
            ),
          ),
      ]);
      return;
    }
    void replaceIn(FoundPlaces found) {
      final text = needsGroups ? '' : pattern.buildReplaceString(null);
      _replaceEach([
        for (var i = 0; i < found.length; i++)
          (range: _rangeOf(found, i), text: found.replacements?[i] ?? text),
      ]);
    }

    if (places != null && !needsGroups) {
      replaceIn(places);
    } else {
      _start(
        replaceIn,
        keepsMarks: true,
        replacement: needsGroups ? pattern : null,
      );
    }
  }

  /// All matches, also those without a mark, or null if they have to be looked for beside
  /// the editor.
  List<FindMatch>? _findAllInEditor({bool captureMatches = false}) =>
      _canSearchBeside
      ? TextModelSearch(_editor.text).findMatchesInTime(
          _searchParams,
          _scopesOrText,
          captureMatches: captureMatches,
          limitResultCount: _noLimit,
          timeLimit: maxTimeInEditor,
        )
      : _findMatches(_decorations.findScopes, captureMatches: captureMatches);

  void _replaceEach(List<({Range range, String text})> replacements) {
    _execute('replaceAll', ReplaceAllCommand(_editor.selection, replacements));
    _search();
  }

  /// Selects all matches, also those without a mark, and gives the keyboard to the text.
  /// The first cursor stays if it is at one.
  void selectAllMatches() => withAllMatches((matches) {
    if (matches.isNotEmpty) {
      final selection = _editor.selection;
      final isAtMatch = matches.any(selection.equalsRange);
      _editor.selections = [
        if (isAtMatch) selection,
        for (final match in matches)
          if (!isAtMatch || !selection.equalsRange(match))
            .fromPositions(match.startPosition, match.endPosition),
      ];
    }
    _editor.focus();
  });

  /// See [FindController.withAllMatches].
  void withAllMatches(void Function(List<Range> matches) action) {
    searchNow();
    void again() => withAllMatches(action);
    if (_waits(again) || _state.status != .done) return;
    if (!_hasMatches) return action(const []);
    if (_places case final places?) {
      action([for (var i = 0; i < places.length; i++) _rangeOf(places, i)]);
    } else if (_findAllInEditor() case final matches?) {
      action([for (final FindMatch(:range) in matches) range]);
    } else {
      _findPlaces(again);
    }
  }

  void _execute(String source, ICommand command) {
    _ignoresContentChanges = true;
    try {
      _editor.pushUndoStop();
      _editor.viewModel.executeCommand(command, source);
      _editor.pushUndoStop();
    } finally {
      _ignoresContentChanges = false;
    }
  }
}

/// A search that waits.
typedef _LateSearch = ({bool moveCursor, List<Range>? scopes});
