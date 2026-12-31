import 'dart:async';
import 'dart:math';

import '../../../../base/common/async.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/commands/replace_command.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/editor_common.dart';
import '../../../common/model.dart';
import '../../../common/model/text_model_search.dart';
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
      }),
    );
    registerDisposable(
      _editor.onDidChangeContent.listen((_) {
        if (_ignoresContentChanges) return;
        // The marks are gone with the old text, if nobody has searched since.
        final isStale = _decorations.isStale;
        if (isStale) _decorations.reset();
        _decorations.setStartPosition(_editor.position);
        _searchAfterEdit.schedule();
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
    super.dispose();
  }

  void _onStateChanged(FindReplaceStateChangedEvent event) {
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
    final findScopes = _joined([
      for (final scope in scopes ?? _decorations.findScopes)
        scope.startLineNumber == scope.endLineNumber
            ? _editor.text.validateRange(scope)
            : _wholeLinesOf(scope, isNew: scopes != null && areScopesNew),
    ]);

    var matches = _findMatches(findScopes, limit: kMatchesLimit);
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
      _moveToNextMatch(_decorations.startPosition);
    }
  }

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
    final before = _editor.selection.startPosition;
    if (!_state.canNavigateBack) {
      // Shows the first one again, instead of doing nothing.
      if (_decorations.matchAfterPosition(before) case final match?) {
        _setCurrentFindMatch(match);
      }
      return;
    }
    var match = _matchBefore(before);
    if (match != null && match.isEmpty && match.startPosition == before) {
      match = _matchBefore(_prevSearchPosition(before));
    }
    if (match != null) _setCurrentFindMatch(match);
  }

  /// Goes to the match after the cursor.
  void moveToNextMatch() {
    searchNow();
    _moveToNextMatch(_editor.selection.endPosition);
  }

  void _moveToNextMatch(Position after) {
    if (!_state.canNavigateForward) {
      // Shows the last one again, instead of doing nothing.
      if (_decorations.matchBeforePosition(after) case final match?) {
        _setCurrentFindMatch(match);
      }
      return;
    }
    var match = _matchAfter(after);
    if (match != null && match.isEmpty && match.startPosition == after) {
      match = _matchAfter(_nextSearchPosition(after));
    }
    if (match != null) _setCurrentFindMatch(match);
  }

  /// The first match that begins at [position] or after it, else the first of all.
  Range? _matchAfter(Position position) {
    final match = _decorations.matchAfterPosition(position);
    if (!_hasMore || match == null || !match.startPosition.isBefore(position)) {
      return match;
    }
    return _searchAfter(position)?.range;
  }

  /// The last match that ends before [position] or there, else the last of all.
  Range? _matchBefore(Position position) {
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
    return _searchBefore(end, match);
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
  }) => TextModelSearch(_editor.text).findMatchesFrom(
    SearchParams(
      _state.searchString,
      isRegex: _state.isRegex,
      matchCase: _state.matchCase,
      wordSeparators: _wordSeparators,
    ),
    scope,
    start,
    captureMatches: captureMatches,
  );

  /// The last match that ends before [position] or there, and is not before [lastMark].
  Range? _searchBefore(Position position, Range lastMark) {
    final model = _editor.text;
    final first = lastMark.startPosition;
    // An expression over line breaks has to be followed from the last mark on.
    final isMultiLine =
        _state.isRegex && isMultilineRegexSource(_state.searchString) ||
        _state.searchString.contains('\n');
    Range? lastFrom(Range scope, Position start) => _matchesFrom(scope, start)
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

  /// Like [_matchAfter], but looks in the text.
  FindMatch? _searchAfter(Position position, {bool captureMatches = false}) {
    final scopes = _scopesOrText;
    FindMatch? firstFrom(Range scope, Position start) =>
        _matchesFrom(scope, start, captureMatches: captureMatches).firstOrNull;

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
    if (!_hasMatches) return;
    final selection = _editor.selection;
    final match = _searchAfter(selection.startPosition, captureMatches: true);
    if (match == null) return;
    if (!selection.equalsRange(match.range)) {
      _decorations.setStartPosition(_editor.position);
      _setCurrentFindMatch(match.range);
      return;
    }
    final text = _replacePattern.buildReplaceString(
      match.matches,
      preserveCase: _state.preserveCase,
    );
    _execute('replace', ReplaceCommand(selection, text));
    _decorations.setStartPosition(_editor.selection.endPosition);
    _search(moveCursor: true);
  }

  /// Replaces all matches, also those without a mark.
  void replaceAll() {
    searchNow();
    if (!_hasMatches) return;
    final pattern = _replacePattern;
    final preserveCase = _state.preserveCase;
    final matches = _findMatches(
      _decorations.findScopes,
      captureMatches: pattern.hasReplacementPatterns || preserveCase,
    );
    _execute(
      'replaceAll',
      ReplaceAllCommand(_editor.selection, [
        for (final FindMatch(:range, :matches) in matches)
          (
            range: range,
            text: pattern.buildReplaceString(
              matches,
              preserveCase: preserveCase,
            ),
          ),
      ]),
    );
    _search();
  }

  /// Selects all matches, also those without a mark. The first cursor stays if it is at
  /// one.
  void selectAllMatches() {
    searchNow();
    if (!_hasMatches) return;
    final selection = _editor.selection;
    final matches = _findMatches(_decorations.findScopes);
    final isAtMatch = matches.any((it) => selection.equalsRange(it.range));
    _editor.selections = [
      if (isAtMatch) selection,
      for (final FindMatch(:range) in matches)
        if (!isAtMatch || !selection.equalsRange(range))
          .fromPositions(range.startPosition, range.endPosition),
    ];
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
