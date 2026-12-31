import 'package:meta/meta.dart';

import '../../../../base/common/event.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../common/core/range.dart';

/// As many matches are marked and counted. If there are more, a move from one to the
/// next and a replacement still find all of them.
const kMatchesLimit = 19999;

/// How far a search is.
enum FindStatus {
  done,

  /// It has just begun beside the editor. What was found before still stands there, so
  /// that nothing flickers if it is done soon.
  begun,

  /// It goes on, and nothing is known.
  searching,

  /// It was ended because it took too long. Nothing is known.
  tookTooLong,
}

/// A part of a [FindReplaceState].
enum FindStatePart {
  searchString,
  replaceString,
  isRevealed,
  isReplaceRevealed,
  isRegex,
  wholeWord,
  matchCase,
  preserveCase,
  searchScope,
  matchesPosition,
  matchesCount,
  currentMatch,
  status,
  loop,
}

/// Says that the [parts] of a [FindReplaceState] have changed.
@immutable
class const FindReplaceStateChangedEvent(
  final Set<FindStatePart> parts, {

  /// Whether the cursor may go to the first match.
  required final bool moveCursor,

  /// Whether the texts to search for and to replace with are worth keeping.
  required final bool updateHistory,
}) {
  bool has(FindStatePart part) => parts.contains(part);
}

/// What the user searches for, and what came of it. The box shows it and changes it.
class FindReplaceState() extends Disposable {
  late final _onDidChange = registerDisposable(
    Emitter<FindReplaceStateChangedEvent>(),
  );
  Event<FindReplaceStateChangedEvent> get onDidChange => _onDidChange.event;

  /// Fires each time the cursor goes to a match, also to the one where it was.
  late final _onDidGoToMatch = registerDisposable(Emitter<Range>());
  Event<Range> get onDidGoToMatch => _onDidGoToMatch.event;

  String get searchString => _searchString;
  String _searchString = '';

  String get replaceString => _replaceString;
  String _replaceString = '';

  /// Whether the box is open.
  bool get isRevealed => _isRevealed;
  bool _isRevealed = false;

  /// Whether the box has the field for the replacement.
  bool get isReplaceRevealed => _isReplaceRevealed;
  bool _isReplaceRevealed = false;

  bool get isRegex => _isRegexOverride ?? _isRegex;
  bool _isRegex = false;
  bool? _isRegexOverride;

  bool get wholeWord => _wholeWordOverride ?? _wholeWord;
  bool _wholeWord = false;
  bool? _wholeWordOverride;

  bool get matchCase => _matchCaseOverride ?? _matchCase;
  bool _matchCase = false;
  bool? _matchCaseOverride;

  bool get preserveCase => _preserveCaseOverride ?? _preserveCase;
  bool _preserveCase = false;
  bool? _preserveCaseOverride;

  /// What the user has chosen, also while something else counts.
  bool get actualIsRegex => _isRegex;
  bool get actualWholeWord => _wholeWord;
  bool get actualMatchCase => _matchCase;
  bool get actualPreserveCase => _preserveCase;

  /// Where to search. Empty means everywhere.
  List<Range> get searchScope => _searchScope;
  List<Range> _searchScope = const [];

  /// Which match the cursor is at, beginning with 1. It is 0 if that is not known.
  int get matchesPosition => _matchesPosition;
  int _matchesPosition = 0;

  /// At most [kMatchesLimit].
  int get matchesCount => _matchesCount;
  int _matchesCount = 0;

  /// The match to which the cursor went last.
  Range? get currentMatch => _currentMatch;
  Range? _currentMatch;

  FindStatus get status => _status;
  FindStatus _status = .done;

  bool _loop = true;

  /// Sets what came of a search. Without [currentMatch] the last one stays.
  void changeMatchInfo({
    required int matchesPosition,
    required int matchesCount,
    Range? currentMatch,
    FindStatus status = .done,
  }) {
    // The count of a text that became shorter can come first.
    if (matchesPosition > matchesCount) matchesPosition = matchesCount;
    final parts = {
      if (_matchesPosition != matchesPosition) FindStatePart.matchesPosition,
      if (_matchesCount != matchesCount) FindStatePart.matchesCount,
      if (currentMatch != null && _currentMatch != currentMatch)
        FindStatePart.currentMatch,
      if (_status != status) FindStatePart.status,
    };
    _status = status;
    _matchesPosition = matchesPosition;
    _matchesCount = matchesCount;
    _currentMatch = currentMatch ?? _currentMatch;
    _tell(parts, moveCursor: false, updateHistory: false);
    if (currentMatch != null) _onDidGoToMatch.fire(currentMatch);
  }

  /// Changes what is given, and tells of it.
  ///
  /// [isRegexOverride] and the others like it count in place of what the user has
  /// chosen, until the next change. An empty [searchScope] means all of the text.
  void change({
    String? searchString,
    String? replaceString,
    bool? isRevealed,
    bool? isReplaceRevealed,
    bool? isRegex,
    bool? isRegexOverride,
    bool? wholeWord,
    bool? wholeWordOverride,
    bool? matchCase,
    bool? matchCaseOverride,
    bool? preserveCase,
    bool? preserveCaseOverride,
    List<Range>? searchScope,
    bool? loop,
    required bool moveCursor,
    bool updateHistory = true,
  }) {
    final oldIsRegex = this.isRegex;
    final oldWholeWord = this.wholeWord;
    final oldMatchCase = this.matchCase;
    final oldPreserveCase = this.preserveCase;
    final parts = {
      if (searchString != null && searchString != _searchString)
        FindStatePart.searchString,
      if (replaceString != null && replaceString != _replaceString)
        FindStatePart.replaceString,
      if (isRevealed != null && isRevealed != _isRevealed)
        FindStatePart.isRevealed,
      if (isReplaceRevealed != null && isReplaceRevealed != _isReplaceRevealed)
        FindStatePart.isReplaceRevealed,
      // Also the same ranges: since they were set the text can have moved.
      if (searchScope != null &&
          (searchScope.isNotEmpty || _searchScope.isNotEmpty))
        FindStatePart.searchScope,
      if (loop != null && loop != _loop) FindStatePart.loop,
    };

    _searchString = searchString ?? _searchString;
    _replaceString = replaceString ?? _replaceString;
    _isRevealed = isRevealed ?? _isRevealed;
    _isReplaceRevealed = isReplaceRevealed ?? _isReplaceRevealed;
    _isRegex = isRegex ?? _isRegex;
    _isRegexOverride = isRegexOverride;
    _wholeWord = wholeWord ?? _wholeWord;
    _wholeWordOverride = wholeWordOverride;
    _matchCase = matchCase ?? _matchCase;
    _matchCaseOverride = matchCaseOverride;
    _preserveCase = preserveCase ?? _preserveCase;
    _preserveCaseOverride = preserveCaseOverride;
    _searchScope = searchScope ?? _searchScope;
    _loop = loop ?? _loop;

    _tell(
      {
        ...parts,
        if (oldIsRegex != this.isRegex) .isRegex,
        if (oldWholeWord != this.wholeWord) .wholeWord,
        if (oldMatchCase != this.matchCase) .matchCase,
        if (oldPreserveCase != this.preserveCase) .preserveCase,
      },
      moveCursor: moveCursor,
      updateHistory: updateHistory,
    );
  }

  void _tell(
    Set<FindStatePart> parts, {
    required bool moveCursor,
    required bool updateHistory,
  }) {
    if (parts.isEmpty) return;
    _onDidChange.fire(
      .new(parts, moveCursor: moveCursor, updateHistory: updateHistory),
    );
  }

  /// Whether there is a match before that of the cursor to go to.
  bool get canNavigateBack => _canNavigateInLoop || matchesPosition != 1;

  /// Whether there is a match after that of the cursor to go to.
  bool get canNavigateForward =>
      _canNavigateInLoop || matchesPosition < matchesCount;

  bool get _canNavigateInLoop => _loop || matchesCount >= kMatchesLimit;
}
