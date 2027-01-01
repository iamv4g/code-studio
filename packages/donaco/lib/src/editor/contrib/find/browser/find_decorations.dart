import 'dart:math' as math;

import '../../../../base/common/lifecycle.dart';
import '../../../../platform/theme/common/colors/editor_colors.dart';
import '../../../../platform/theme/common/colors/minimap_colors.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/model.dart';
import '../../../common/model/text_model.dart';

/// Above that many matches the overview ruler gets one mark for those that are close to
/// each other.
const _kMaxOverviewMarks = 1000;

/// The marks of the matches in one editor. They move with the text.
class FindDecorations(final CodeEditor _editor) implements IDisposable {
  /// In the order of the text. As no match grows and none covers another, an edit
  /// leaves them in that order.
  List<String> _matches = [];
  ModelDecorationOptions _matchOptions = findMatch;

  List<String> _overviewMarks = [];
  List<String> _scopes = [];

  /// The match that the cursor went to, and the mark of its lines.
  String? _currentMatch;
  String? _currentLines;

  /// Where the cursor was before the search moved it.
  Position get startPosition => _startPosition;
  Position _startPosition = _editor.position;

  @override
  void dispose() {
    _editor.changeDecorations(
      (accessor) => accessor.deltaDecorations([
        ..._matches,
        ..._overviewMarks,
        ..._scopes,
        ?_currentLines,
      ], const []),
    );
    reset();
  }

  /// Forgets the marks, which went away with the text.
  void reset() {
    _matches = [];
    _overviewMarks = [];
    _scopes = [];
    _currentMatch = null;
    _currentLines = null;
  }

  int get count => _matches.length;

  /// Whether the editor shows another text than that of the marks, or all of it was
  /// replaced.
  bool get isStale {
    final mark = _matches.firstOrNull ?? _scopes.firstOrNull;
    return mark != null && _editor.text.getDecorationRange(mark) == null;
  }

  /// The parts of the text to search in. Empty means all of it.
  List<Range> get findScopes =>
      _scopes.map(_editor.text.getDecorationRange).nonNulls.toList();

  /// Begins the next search at [position], so that no match is the one of the cursor
  /// any more.
  void setStartPosition(Position position) {
    _startPosition = position;
    setCurrentFindMatch(null);
  }

  /// The match [index], beginning with 0.
  Range? getDecorationRangeAt(int index) =>
      index >= 0 && index < _matches.length ? _rangeAt(index) : null;

  /// It is there as long as the text is.
  Range _rangeAt(int index) =>
      _editor.text.getDecorationRange(_matches[index])!;

  /// The index of the first match for which [test] holds, or [count] if there is none.
  /// It has to hold for all matches after that too.
  int _firstWhere(bool Function(Range match) test) {
    var low = 0;
    var high = _matches.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (test(_rangeAt(middle))) {
        high = middle;
      } else {
        low = middle + 1;
      }
    }
    return low;
  }

  /// The index of the match that is exactly [range], or -1.
  int _indexOf(Range range) {
    final start = range.startPosition;
    for (
      var i = _firstWhere((match) => !match.startPosition.isBefore(start));
      i < _matches.length;
      i++
    ) {
      final match = _rangeAt(i);
      if (match.equalsRange(range)) return i;
      // What was deleted leaves matches at one place.
      if (match.startPosition != start) break;
    }
    return -1;
  }

  /// Which match [range] is, or the first one that it touches, beginning with 1. It is 0
  /// if there is none.
  int getCurrentMatchesPosition(Range range) {
    final index = _indexOf(range);
    if (index >= 0) return index + 1;
    final first = _firstWhere(
      (match) => !match.endPosition.isBefore(range.startPosition),
    );
    return first < _matches.length &&
            !range.endPosition.isBefore(_rangeAt(first).startPosition)
        ? first + 1
        : 0;
  }

  /// Marks [nextMatch] as the match of the cursor, and with null none. Returns which one
  /// it is, beginning with 1, or 0 if it is none.
  int setCurrentFindMatch(Range? nextMatch) {
    final index = nextMatch == null ? -1 : _indexOf(nextMatch);
    final oldMatch = _currentMatch;
    if (oldMatch == null && index < 0) return 0;
    _editor.changeDecorations((accessor) {
      if (oldMatch != null) {
        accessor.changeDecorationOptions(oldMatch, _matchOptions);
      }
      if (index < 0) {
        _currentMatch = null;
        _setCurrentLines(accessor, null);
        return;
      }
      accessor.changeDecorationOptions(
        _currentMatch = _matches[index],
        currentFindMatch,
      );
      var lines = _rangeAt(index);
      if (lines.startLineNumber != lines.endLineNumber &&
          lines.endColumn == 1) {
        final lastLine = lines.endLineNumber - 1;
        lines = lines.setEndPosition(
          lastLine,
          _editor.text.getLineMaxColumn(lastLine),
        );
      }
      _setCurrentLines(accessor, lines);
    });
    return index + 1;
  }

  void _setCurrentLines(
    IModelDecorationsChangeAccessor accessor,
    Range? range,
  ) {
    _currentLines = accessor
        .deltaDecorations(
          [?_currentLines],
          [if (range != null) .new(range: range, options: _rangeHighlight)],
        )
        .firstOrNull;
  }

  /// Marks [findMatches], which are in the order of the text, and the [findScopes] in
  /// which they were found.
  void set(List<FindMatch> findMatches, List<Range> findScopes) {
    final hasMany = findMatches.length > _kMaxOverviewMarks;
    _matchOptions = hasMany ? _findMatchNoOverview : findMatch;
    _editor.changeDecorations((accessor) {
      _currentMatch = null;
      _matches = accessor.deltaDecorations(_matches, [
        for (final FindMatch(:range) in findMatches)
          .new(range: range, options: _matchOptions),
      ]);
      _overviewMarks = accessor.deltaDecorations(_overviewMarks, [
        if (hasMany)
          for (final range in _joinLines(findMatches))
            .new(range: range, options: _findMatchOnlyOverview),
      ]);
      _setCurrentLines(accessor, null);
    });
    setScopes(findScopes);
  }

  /// Marks only the [findScopes]. The matches stay.
  void setScopes(List<Range> findScopes) => _editor.changeDecorations(
    (accessor) => _scopes = accessor.deltaDecorations(_scopes, [
      for (final range in findScopes) .new(range: range, options: _findScope),
    ]),
  );

  /// The lines of [matches], as one range where the ruler has no room between them.
  Iterable<Range> _joinLines(List<FindMatch> matches) sync* {
    final height = _editor.getOption(.layoutInfo).height;
    final pixelsPerLine = height / _editor.text.lineCount;
    // Without a height nothing is seen of them.
    final delta = pixelsPerLine > 0
        ? math.max(2, (3 / pixelsPerLine).ceil())
        : _editor.text.lineCount;

    var start = matches.first.range.startLineNumber;
    var end = matches.first.range.endLineNumber;
    for (final FindMatch(:range) in matches) {
      if (range.startLineNumber > end + delta) {
        yield Range(start, 1, end, 1);
        start = range.startLineNumber;
      }
      end = math.max(end, range.endLineNumber);
    }
    yield Range(start, 1, end, 1);
  }

  /// The last match that ends before [position] or there. If there is none, the last of
  /// the text.
  Range? matchBeforePosition(Position position) {
    if (_matches.isEmpty) return null;
    final index = _firstWhere((match) => position.isBefore(match.endPosition));
    return _rangeAt((index == 0 ? _matches.length : index) - 1);
  }

  /// The first match that begins at [position] or after it. If there is none, the first
  /// of the text.
  Range? matchAfterPosition(Position position) {
    if (_matches.isEmpty) return null;
    final index = _firstWhere(
      (match) => !match.startPosition.isBefore(position),
    );
    return _rangeAt(index == _matches.length ? 0 : index);
  }

  static final _overviewRuler = ModelDecorationOverviewRulerOptions(
    color: ThemeDecorationColor(.new(kOverviewRulerFindMatchForeground.id)),
  );
  static final _minimap = ModelDecorationMinimapOptions(
    color: ThemeDecorationColor(.new(kMinimapFindMatch.id)),
    position: .inline,
  );

  /// The match of the cursor.
  static final currentFindMatch = ModelDecorationOptions(
    description: 'current-find-match',
    stickiness: .neverGrowsWhenTypingAtEdges,
    zIndex: 13,
    className: 'currentFindMatch',
    inlineClassName: 'currentFindMatchInline',
    showIfCollapsed: true,
    overviewRuler: _overviewRuler,
    minimap: _minimap,
  );

  /// Another match.
  static final findMatch = ModelDecorationOptions(
    description: 'find-match',
    stickiness: .neverGrowsWhenTypingAtEdges,
    zIndex: 10,
    className: 'findMatch',
    inlineClassName: 'findMatchInline',
    showIfCollapsed: true,
    overviewRuler: _overviewRuler,
    minimap: _minimap,
  );

  static final _findMatchNoOverview = ModelDecorationOptions(
    description: 'find-match-no-overview',
    stickiness: .neverGrowsWhenTypingAtEdges,
    className: 'findMatch',
    inlineClassName: 'findMatchInline',
    showIfCollapsed: true,
  );

  static final _findMatchOnlyOverview = ModelDecorationOptions(
    description: 'find-match-only-overview',
    stickiness: .neverGrowsWhenTypingAtEdges,
    overviewRuler: _overviewRuler,
  );

  static final _rangeHighlight = ModelDecorationOptions(
    description: 'find-range-highlight',
    stickiness: .neverGrowsWhenTypingAtEdges,
    className: 'rangeHighlight',
    isWholeLine: true,
  );

  static final _findScope = ModelDecorationOptions(
    description: 'find-scope',
    className: 'findScope',
    isWholeLine: true,
  );
}
