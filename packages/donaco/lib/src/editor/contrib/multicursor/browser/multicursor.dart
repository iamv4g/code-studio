import 'dart:math';

import 'package:collection/collection.dart';

import '../../../../base/common/event.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../../base/common/uint.dart';
import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/cursor/cursor_word_operations.dart';
import '../../../common/model.dart';
import '../../find/browser/find_controller.dart';
import '../../find/browser/find_state.dart';
import '../../word_highlighter/browser/near_places.dart';
import 'add_cursors.dart';

/// A text to look for, letter by letter.
typedef SelectedTextSearch = ({String text, bool wholeWord, bool matchCase});

/// What the commands look for, one after the other, until the user does something else.
sealed class const _Session();

/// What the find box looks for, because the user is in it.
class const _BoxSession() extends _Session;

/// What was selected, or the word at the cursor.
class _TextSession(
  final SelectedTextSearch search, {

  /// The word at the cursor, until it is selected. It is the first match.
  Range? word,

  /// Whether the word at a single cursor is looked for in its own way, whatever the find
  /// box is set to. The box has these choices as long as the session goes on.
  final bool isolatesOptions = false,

  /// Whether the find box shows how this one looks for matches, and a change there ends
  /// it.
  required final bool followsBox,
}) extends _Session {
  Range? word = word;
}

/// Selects the next place with what is selected, the one before, or all of them, each
/// with its own cursor.
///
/// What it looks for is also in the find box, see [FindController.state].
class MultiCursorController(final CodeEditor _editor) extends Disposable {
  static const contribution = EditorContribution(MultiCursorController.new);

  static MultiCursorController? of(ICommandEditor editor) =>
      editor.getContribution(contribution);

  _Session? _session;

  final _onDidEndSession = Emitter<void>();

  /// [selectedText] can be another one now.
  Event<void> get onDidEndSession => _onDidEndSession.event;

  /// What it listens to while there is a session.
  late final _listeners = registerDisposable(DisposableStore());

  bool _isSelecting = false;

  this {
    // From the beginning on: who listens later than this does not find a session that is
    // over.
    registerDisposable(
      _editor.onDidChangeCursor.listen((_) {
        if (!_isSelecting) _end();
      }),
    );
    registerDisposable(_editor.onDidChangeText.listen((_) => _end()));
    registerDisposable(
      _editor.onDidChangeTextFocus.listen((hasFocus) {
        if (!hasFocus || !_usesFindOptions) _end();
      }),
    );
    registerDisposable(
      _editor.onDidChangeOptions.listen((event) {
        if (event.hasChanged(.selectedTextMatchMode)) _end();
      }),
    );
  }

  @override
  void dispose() {
    _end();
    _onDidEndSession.dispose();
    super.dispose();
  }

  FindController? get _find => FindController.of(_editor);

  ITextModel get _text => _editor.text;

  String? _separatorsFor({required bool wholeWord}) =>
      wholeWord ? _editor.getOption(.wordSeparators) : null;

  static bool _isInBox(CodeEditor editor, FindReplaceState state) =>
      !editor.hasTextFocus && state.isRevealed && state.searchString.isNotEmpty;

  /// Whether what is selected is looked for as the find box looks for its text.
  bool get _usesFindOptions =>
      _editor.getOption(.selectedTextMatchMode) == .findOptions;

  ({bool wholeWord, bool matchCase}) _optionsForSelection(
    FindReplaceState state,
  ) => switch (_editor.getOption(.selectedTextMatchMode)) {
    .findOptions => (wholeWord: state.wholeWord, matchCase: state.matchCase),
    .caseSensitive => (wholeWord: false, matchCase: true),
    .caseInsensitive => (wholeWord: false, matchCase: false),
  };

  // region The session

  /// The session that goes on, or a new one. Null if there is nothing to look for.
  _Session? _begin(FindController find) {
    if (_session case final session?) return session;
    final state = find.state;
    final session = _isInBox(_editor, state)
        ? const _BoxSession()
        : _sessionFromText(state);
    if (session == null) return null;
    _session = session;
    if (session case _TextSession(:final search, :final isolatesOptions)) {
      state.change(
        searchString: state.isRegex && !isolatesOptions
            ? RegExp.escape(search.text)
            : search.text,
        wholeWordOverride: isolatesOptions ? true : null,
        matchCaseOverride: isolatesOptions ? true : null,
        isRegexOverride: isolatesOptions ? false : null,
        moveCursor: false,
      );
      // Who hears of it can move the cursors or show another text.
      if (_session != session) return null;
    }
    _listeners.add(
      state.onDidChange.listen((event) => _onFindChanged(state, event)),
    );
    return session;
  }

  _TextSession? _sessionFromText(FindReplaceState state) {
    final selections = _editor.selections;
    final selection = selections.first;
    final word = selection.isEmpty ? _wordAt(selection.position) : null;
    if (selection.isEmpty && word == null) return null;
    final text = word == null
        ? getSelectionSearchString(_editor, takesLines: true)
        : _text.getValueInRange(word);
    if (text == null) return null;
    if (word != null && selections.length == 1) {
      return _TextSession(
        (text: text, wholeWord: true, matchCase: true),
        word: word,
        isolatesOptions: true,
        followsBox: true,
      );
    }
    final (:wholeWord, :matchCase) = _optionsForSelection(state);
    return _TextSession(
      (text: text, wholeWord: wholeWord, matchCase: matchCase),
      word: word,
      followsBox: _usesFindOptions,
    );
  }

  /// What the next match would be looked for with, if something is selected and the find
  /// box does not have its own text for it. Null also if that is longer than [maxLength].
  SelectedTextSearch? selectedText({int? maxLength}) {
    bool isTooLong(int length) => maxLength != null && length > maxLength;

    switch (_session) {
      case _BoxSession():
        return null;
      case _TextSession(:final search, :final word):
        return word != null || isTooLong(search.text.length) ? null : search;
      case null:
    }
    final state = _find?.state;
    if (state == null || _isInBox(_editor, state)) return null;
    final selections = _editor.selections;
    final selection = selections.first;
    if (selection.isEmpty ||
        isTooLong(_text.getValueLengthInRange(selection, .lf))) {
      return null;
    }
    final (:wholeWord, :matchCase) = _optionsForSelection(state);
    return selectSameText(_text, selections, matchCase: matchCase)
        ? (
            text: _text.getValueInRange(selection, .lf),
            wholeWord: wholeWord,
            matchCase: matchCase,
          )
        : null;
  }

  Range? _wordAt(Position position) => switch (getConfiguredWordAtPosition(
    _editor.viewModel.cursorConfig,
    _text,
    position,
  )) {
    final word? => Range(
      position.lineNumber,
      word.startColumn,
      position.lineNumber,
      word.endColumn,
    ),
    null => null,
  };

  void _onFindChanged(
    FindReplaceState state,
    FindReplaceStateChangedEvent event,
  ) {
    switch (_session) {
      case _BoxSession():
        final hasOtherOptions = event.has(.matchCase) || event.has(.wholeWord);
        if (event.has(.isRevealed) && !state.isRegex && !hasOtherOptions) {
          // The user has closed the box and goes on in the text.
          _session = _TextSession((
            text: state.searchString,
            wholeWord: state.wholeWord,
            matchCase: state.matchCase,
          ), followsBox: true);
          _onDidEndSession.fire(null);
        } else if (event.has(.isRevealed) ||
            event.has(.searchString) ||
            event.has(.isRegex) ||
            hasOtherOptions) {
          _end();
        }
      case _TextSession(:final followsBox):
        if (followsBox && (event.has(.matchCase) || event.has(.wholeWord))) {
          _end();
        }
      case null:
    }
  }

  void _end() {
    final session = _session;
    if (session == null) return;
    // Before the find box hears of it, and with it who shows the matches.
    _session = null;
    _listeners.clear();
    if (session case _TextSession(isolatesOptions: true)) {
      _find?.state.change(moveCursor: false);
    }
    _onDidEndSession.fire(null);
  }

  // endregion

  void _select(List<Selection> selections) {
    final viewModel = _editor.viewModel;
    final before = viewModel.selections;
    _isSelecting = true;
    try {
      _editor.selections = selections;
    } finally {
      _isSelecting = false;
    }
    announceNewCursors(_editor, viewModel, before);
  }

  /// Adds the next match, or the one before, to what is selected. If [moves] is true, it
  /// takes the place of the one that was added last.
  void addMatch({required bool isNext, bool moves = false}) {
    final find = _find;
    if (find == null || !_editor.hasOpenText) return;
    if (_session == null && isNext && !moves && _selectsWords(find.state)) {
      return;
    }
    final session = _begin(find);
    if (session == null) return;

    void add(Range match) {
      final selections = _editor.selections;
      if (moves) selections.removeLast();
      _select([
        ...selections,
        .fromPositions(match.startPosition, match.endPosition),
      ]);
      if (_editor.hasOpenText) {
        _editor.reveal(match, place: .centerIfOutsideViewport);
      }
    }

    final last = _editor.selections.last;
    final from = isNext ? last.endPosition : last.startPosition;
    switch (session) {
      case _BoxSession():
        find
          ..highlightFindOptions()
          ..withMatchFrom(from, add, isNext: isNext);
      case _TextSession(:final word?):
        session.word = null;
        add(word);
      case _TextSession(:final search):
        if (session.followsBox) {
          find.highlightFindOptions();
        }
        if (_findMatch(search, from, isNext: isNext) case final match?) {
          add(match);
        }
    }
  }

  Range? _findMatch(
    SelectedTextSearch search,
    Position from, {
    required bool isNext,
  }) {
    final (:text, :wholeWord, :matchCase) = search;
    final find = isNext ? _text.findNextMatch : _text.findPreviousMatch;
    return find(
      text,
      from,
      isRegex: false,
      matchCase: matchCase,
      wordSeparators: _separatorsFor(wholeWord: wholeWord),
      captureMatches: false,
    )?.range;
  }

  /// With several cursors that do not all select the same text, selects the word at each
  /// one that selects nothing. Returns whether that is so.
  bool _selectsWords(FindReplaceState state) {
    final selections = _editor.selections;
    if (selections.length == 1 ||
        selectSameText(
          _text,
          selections,
          matchCase: _isInBox(_editor, state)
              ? state.matchCase
              : _optionsForSelection(state).matchCase,
        )) {
      return false;
    }
    _select([
      for (final selection in selections)
        if (selection.isEmpty)
          switch (_wordAt(selection.position)) {
            final word? => .fromPositions(word.startPosition, word.endPosition),
            null => selection,
          }
        else
          selection,
    ]);
    return true;
  }

  /// Selects all matches. The first cursor is at that of the selection, if it is at one.
  void selectAll() {
    final find = _find;
    if (find == null || !_editor.hasOpenText) return;
    final state = find.state;
    if (state.isRegex &&
        state.isRevealed &&
        state.searchString.isNotEmpty &&
        (_usesFindOptions || !_editor.hasTextFocus)) {
      // An expression in the box counts more than what is selected.
      return find.withAllMatches(_selectAll);
    }
    switch (_begin(find)) {
      case _BoxSession():
        find
          ..highlightFindOptions()
          ..withAllMatches(_selectAll);
      case final _TextSession session:
        if (session.followsBox) {
          find.highlightFindOptions();
        }
        final own = session.word ?? _editor.selection;
        final matches = _findMatches(session.search, find.scopes, own);
        // Without one the word at the cursor is still the next match.
        if (matches.isNotEmpty) session.word = null;
        _selectAll(matches, own: own);
      case null:
    }
  }

  int get _limit => _editor.getOption(.multiCursorLimit);

  /// The matches of [search]: one more than there can be cursors, so that the user is
  /// told of the limit. If they end before [own], the one there comes first.
  List<Range> _findMatches(
    SelectedTextSearch search,
    List<Range> scopes,
    Range own,
  ) {
    List<Range> find(List<Range> scopes, int limit) => [
      for (final match in _text.findMatches(
        search.text,
        searchScope: scopes.isEmpty ? null : scopes,
        isRegex: false,
        matchCase: search.matchCase,
        wordSeparators: _separatorsFor(wholeWord: search.wholeWord),
        captureMatches: false,
        limitResultCount: limit,
      ))
        match.range,
    ];

    final matches = find(scopes, _limit + 1);
    if (matches.length > _limit &&
        // The limit is that of each scope.
        (scopes.length > 1 ||
            matches.last.startPosition.isBefore(own.startPosition))) {
      // One that only touches it can begin above it or end below.
      final lineBreaks = '\n'.allMatches(search.text).length;
      final endLineNumber = min(
        own.endLineNumber + lineBreaks,
        _text.lineCount,
      );
      final lines = Range(
        // Where places with a line break could overlap, those above decide which count.
        lineBreaks > 0 &&
                canOverlapItself(search.text, matchCase: search.matchCase)
            ? 1
            : own.startLineNumber - lineBreaks,
        1,
        endLineNumber,
        _text.getLineMaxColumn(endLineNumber),
      );
      final parts = scopes.isEmpty
          ? [lines]
          : [for (final scope in scopes) ?scope.intersectRanges(lines)];
      // Without a part it would search everywhere.
      final match = parts.isEmpty
          ? null
          : _matchAt(own, find(parts, kMaxSafeSmallInteger));
      if (match != null && !matches.contains(match)) matches.insert(0, match);
    }
    return matches;
  }

  static bool _isAt(Range match, Range place) =>
      match.intersectRanges(place) != null;

  /// The match that is [place], else the first one that touches it.
  static Range? _matchAt(Range place, List<Range> matches) =>
      matches.firstWhereOrNull(place.equalsRange) ??
      matches.firstWhereOrNull((match) => _isAt(match, place));

  void _selectAll(List<Range> matches, {Range? own}) {
    if (matches.isEmpty) return;
    final place = own ?? _editor.selection;
    final first = _matchAt(place, matches) ?? matches.first;
    _select([
      for (final match in [
        first,
        for (final match in matches)
          if (match != first) match,
      ].take(_limit + 1))
        .fromPositions(match.startPosition, match.endPosition),
    ]);
  }
}

/// Whether each of [selections] selects the same text.
bool selectSameText(
  ITextModel model,
  List<Selection> selections, {
  required bool matchCase,
}) {
  String textOf(Range range) {
    final text = model.getValueInRange(range);
    return matchCase ? text : text.toLowerCase();
  }

  final first = textOf(selections.first);
  return selections
      .skip(1)
      .every((selection) => !selection.isEmpty && textOf(selection) == first);
}

/// A command for the places with what is selected.
class const _MatchCommand(
  super.id,
  final void Function(MultiCursorController controller) _run, {

  /// Whether it is only for a text that the user can change.
  final bool _changesText = false,
}) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      MultiCursorController.of(editor) != null &&
      FindController.of(editor) != null &&
      !(_changesText && editor.viewModel.cursorConfig.readOnly);

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    if (MultiCursorController.of(editor) case final controller?) {
      _run(controller);
    }
  }
}

/// The commands for the places with what is selected.
abstract final class MultiCursorCommands {
  static const EditorCommand<void> addNextMatch = _MatchCommand(
    'editor.action.addSelectionToNextFindMatch',
    _addNext,
  );
  static const EditorCommand<void> addPreviousMatch = _MatchCommand(
    'editor.action.addSelectionToPreviousFindMatch',
    _addPrevious,
  );
  static const EditorCommand<void> moveToNextMatch = _MatchCommand(
    'editor.action.moveSelectionToNextFindMatch',
    _moveToNext,
  );
  static const EditorCommand<void> moveToPreviousMatch = _MatchCommand(
    'editor.action.moveSelectionToPreviousFindMatch',
    _moveToPrevious,
  );
  static const EditorCommand<void> selectAllMatches = _MatchCommand(
    'editor.action.selectHighlights',
    _selectAll,
  );
  static const EditorCommand<void> changeAll = _MatchCommand(
    'editor.action.changeAll',
    _selectAll,
    changesText: true,
  );

  static void _addNext(MultiCursorController it) => it.addMatch(isNext: true);
  static void _addPrevious(MultiCursorController it) =>
      it.addMatch(isNext: false);
  static void _moveToNext(MultiCursorController it) =>
      it.addMatch(isNext: true, moves: true);
  static void _moveToPrevious(MultiCursorController it) =>
      it.addMatch(isNext: false, moves: true);
  static void _selectAll(MultiCursorController it) => it.selectAll();

  static const all = <EditorCommand<Object?>>[
    ...[addNextMatch, addPreviousMatch, moveToNextMatch, moveToPreviousMatch],
    ...[selectAllMatches, changeAll],
  ];

  static const _weight = KeyBindingWeight.editorContrib;

  static const keyBindings = [
    KeyBinding(
      addNextMatch,
      [.new(.keyD, ctrlCmd: true)],
      weight: _weight,
      whileInWidget: true,
    ),
    KeyBinding(
      moveToNextMatch,
      [.new(.keyK, ctrlCmd: true, then: .new(.keyD, ctrlCmd: true))],
      weight: _weight,
      whileInWidget: true,
    ),
    KeyBinding(
      selectAllMatches,
      [.new(.keyL, ctrlCmd: true, shift: true)],
      weight: _weight,
      whileInWidget: true,
    ),
    KeyBinding(changeAll, [.new(.f2, ctrlCmd: true)], weight: _weight),
  ];
}
