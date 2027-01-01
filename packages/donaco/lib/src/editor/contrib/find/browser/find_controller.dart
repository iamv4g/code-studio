import 'dart:async';

import '../../../../base/common/errors.dart';
import '../../../../base/common/event.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../../nls.dart';
import '../../../../platform/quickinput/common/quick_input.dart';
import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/config/editor_options.dart';
import '../../../common/core/editor_color_registry.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/cursor/cursor_word_operations.dart';
import '../../../common/model.dart';
import '../../../common/model/text_model.dart';
import 'field_history.dart';
import 'find_box.dart';
import 'find_model.dart';
import 'find_services.dart';
import 'find_state.dart';

const _kNls = Nls('vs/editor/contrib/find/browser/findController');

/// A longer selection is not searched for.
const _kMaxSearchStringLength = 524288;

/// What to search for when the cursor is in [editor] where it is: the word there, or
/// what is selected. Null if there is nothing, or if the selection has several lines and
/// [takesLines] is false. With [onlySelected] a word does not count.
String? getSelectionSearchString(
  CodeEditor editor, {
  bool takesLines = false,
  bool onlySelected = false,
}) {
  if (!editor.hasOpenText) return null;
  final selection = editor.selection;
  if (!takesLines && selection.startLineNumber != selection.endLineNumber) {
    return null;
  }
  if (!selection.isEmpty) {
    return editor.text.getValueLengthInRange(selection) <
            _kMaxSearchStringLength
        // The search takes each line break for this one.
        ? editor.text.getValueInRange(selection, .lf)
        : null;
  }
  if (onlySelected) return null;
  return getConfiguredWordAtPosition(
    editor.viewModel.cursorConfig,
    editor.text,
    selection.startPosition,
  )?.word;
}

/// A field of the find box.
enum FindField { find, replace }

/// Where the find box takes the first text to search for from.
enum FindSeed {
  none,

  /// The word at the cursor or what is selected in one line.
  selection,

  /// The same, also with several lines.
  selectedLines,
}

/// Finds and replaces in one editor. It is there for each, and has a [FindModel] while
/// the find box is open.
class FindController(final CodeEditor _editor) extends Disposable {
  static const contribution = EditorContribution(FindController.new);

  static FindController? of(ICommandEditor editor) =>
      editor.getContribution(contribution);

  /// What is searched for. The box shows it and changes it.
  final FindReplaceState state = FindReplaceState();

  FindModel? _model;

  /// The field of the box that has the keyboard. The box says it.
  FindField? get focusedField => _focusedField;
  FindField? _focusedField;
  set focusedField(FindField? field) {
    if (field != _focusedField) _model?.forgetWish();
    _focusedField = field;
  }

  /// The box should give the keyboard to this field.
  Event<FindField> get onDidAskForFocus => _onDidAskForFocus.event;
  late final _onDidAskForFocus = registerDisposable(Emitter<FindField>());

  IFindMemory get _memory => _editor.services.findMemory;

  /// The box, as long as it is open.
  FindBox? get box => _box;
  FindBox? _box;

  /// How wide the user has made the box, in pixels, also for the next time.
  double? boxWidth;

  FindOptionsHint? _optionsHint;

  /// What was searched for in the box.
  late final searches = _createHistory(
    () => _editor.getOption(.find).history,
    () => _memory.searches,
    (texts) => _memory.searches = texts,
  );

  /// What took the place of a match.
  late final replacements = _createHistory(
    () => _editor.getOption(.find).replaceHistory,
    () => _memory.replacements,
    (texts) => _memory.replacements = texts,
  );

  /// One that no other editor may see is kept here.
  static FieldHistory _createHistory(
    FindHistory Function() readOption,
    List<String> Function() read,
    void Function(List<String> texts) write,
  ) {
    var own = const <String>[];
    return FieldHistory(
      read: () => readOption() == .never ? own : read(),
      write: (texts) => readOption() == .never ? own = texts : write(texts),
    );
  }

  this {
    registerDisposable(state);
    _takeChoices();
    registerDisposable(state.onDidChange.listen(_onStateChanged));
    registerDisposable(
      _editor.onDidChangeText.listen((_) {
        _disposeModel();
        _takeChoices(searchScope: const []);
        if (_editor.hasOpenText && state.isRevealed) start();
      }),
    );
  }

  @override
  void dispose() {
    _disposeModel();
    _closeBox();
    hideOptionsHint();
    super.dispose();
  }

  void _disposeModel() {
    _model?.dispose();
    _model = null;
  }

  void _takeChoices({List<Range>? searchScope}) {
    final (:isRegex, :wholeWord, :matchCase, :preserveCase) = _memory.choices;
    state.change(
      isRegex: isRegex,
      wholeWord: wholeWord,
      matchCase: matchCase,
      preserveCase: preserveCase,
      searchScope: searchScope,
      moveCursor: false,
    );
  }

  void _onStateChanged(FindReplaceStateChangedEvent event) {
    if (event.has(.isRegex) ||
        event.has(.wholeWord) ||
        event.has(.matchCase) ||
        event.has(.preserveCase)) {
      // Each part by itself: meanwhile another editor can have changed the others.
      final old = _memory.choices;
      _memory.choices = (
        isRegex: event.has(.isRegex) ? state.actualIsRegex : old.isRegex,
        wholeWord: event.has(.wholeWord)
            ? state.actualWholeWord
            : old.wholeWord,
        matchCase: event.has(.matchCase)
            ? state.actualMatchCase
            : old.matchCase,
        preserveCase: event.has(.preserveCase)
            ? state.actualPreserveCase
            : old.preserveCase,
      );
    }
    if (event.has(.isRevealed)) {
      if (state.isRevealed) {
        hideOptionsHint();
        _box = FindBox(_editor, this);
      } else {
        _disposeModel();
        _closeBox();
      }
    }
    if (event.has(.searchString)) tellFindClipboard();
  }

  void _closeBox() {
    _box?.dispose();
    _box = null;
  }

  /// Shows how the editor searches, for one who may not see it.
  void highlightFindOptions({bool ignoreWhenVisible = false}) {
    if (_box case final box?) {
      if (!ignoreWhenVisible) box.highlightOptions();
    } else if (_optionsHint case final hint?) {
      hint.stay();
    } else {
      _optionsHint = FindOptionsHint(_editor, this);
    }
  }

  void hideOptionsHint() {
    _optionsHint?.dispose();
    _optionsHint = null;
  }

  /// The name of [button] and its key.
  String labelOfButton(FindBoxButton button) =>
      _labels[button] ??= button.labelIn(_editor.services.keyBindings);
  final _labels = <FindBoxButton, String>{};

  /// The clipboard that all applications of the system share for what they search for,
  /// if this editor uses it.
  IFindClipboard? get _clipboard =>
      _editor.hasOpenText &&
          _editor.getOption(.find).globalFindClipboard &&
          !_editor.text.isTooLargeForSyncing
      ? _editor.services.findClipboard
      : null;

  void tellFindClipboard() => _clipboard?.write(state.searchString).ignore();

  /// Searches for what another application has put there meanwhile.
  Future<void> readFindClipboard() async {
    final text = await _clipboard?.read() ?? '';
    if (text.isNotEmpty && state.isRevealed && _editor.hasOpenText) {
      state.change(searchString: text, moveCursor: false);
    }
  }

  /// Closes the box and gives the keyboard back to the text.
  void close() {
    state.change(isRevealed: false, searchScope: const [], moveCursor: false);
    _editor.focus();
  }

  void toggleMatchCase() {
    state.change(matchCase: !state.matchCase, moveCursor: false);
    _showOptions();
  }

  void toggleWholeWord() {
    state.change(wholeWord: !state.wholeWord, moveCursor: false);
    _showOptions();
  }

  void toggleRegex() {
    state.change(isRegex: !state.isRegex, moveCursor: false);
    _showOptions();
  }

  void _showOptions() {
    if (!state.isRevealed) highlightFindOptions();
  }

  void togglePreserveCase() =>
      state.change(preserveCase: !state.preserveCase, moveCursor: false);

  /// Searches in what is selected, or again everywhere.
  void toggleSearchScope() {
    if (state.searchScope.isNotEmpty) {
      state.change(searchScope: const [], moveCursor: true);
    } else if (_editor.hasOpenText) {
      final scopes = [
        for (final scope in _selectedScopes.map(_withoutLineBreak))
          if (!scope.isEmpty) scope,
      ];
      if (scopes.isNotEmpty) {
        state.change(searchScope: scopes, moveCursor: true);
      }
    }
  }

  /// The rest of a line that is selected with its line break is only that rest, where
  /// [FindModel] would take the whole line.
  Range _withoutLineBreak(Range scope) =>
      scope.endColumn == 1 && scope.endLineNumber == scope.startLineNumber + 1
      ? Range(
          scope.startLineNumber,
          scope.startColumn,
          scope.startLineNumber,
          _editor.text.getLineMaxColumn(scope.startLineNumber),
        )
      : scope;

  List<Range> get _selectedScopes => [
    for (final selection in _editor.selections)
      if (!selection.isEmpty) selection,
  ];

  /// Searches for [searchString] itself, also if the user searches for expressions.
  void setSearchString(String searchString) => state.change(
    searchString: state.isRegex ? RegExp.escape(searchString) : searchString,
    moveCursor: false,
  );

  /// Opens the box, or begins anew if it is open, and searches for what [arguments]
  /// say, or for what [seed] finds.
  ///
  /// Without either of them [asksFindClipboard] is for the clipboard of the system. Only
  /// then the search begins later, and there is something to wait for.
  FutureOr<void> start({
    FindSeed seed = .none,
    bool asksFindClipboard = false,
    bool revealsReplace = false,
    bool updatesSearchScope = false,
    FindField? focus,
    FindArguments? arguments,
  }) {
    if (!_editor.hasOpenText) return null;

    updatesSearchScope =
        updatesSearchScope ||
        switch (_editor.getOption(.find).autoFindInSelection) {
          .always => true,
          .never => false,
          .multiline =>
            _editor.selection.startLineNumber !=
                _editor.selection.endLineNumber,
        };
    final fromEditor = switch (seed) {
      .none => null,
      .selection => getSelectionSearchString(
        _editor,
        onlySelected:
            _editor.getOption(.find).seedSearchStringFromSelection ==
            .selection,
      ),
      // The lines are where to search.
      .selectedLines when updatesSearchScope => null,
      .selectedLines => getSelectionSearchString(_editor, takesLines: true),
    };
    final searchString = switch (fromEditor) {
      null || '' => arguments?.searchString,
      _ when state.isRegex => RegExp.escape(fromEditor),
      _ => fromEditor,
    };

    void begin(String? searchString) => _begin(
      arguments: arguments,
      searchString: searchString,
      revealsReplace: revealsReplace,
      updatesSearchScope: updatesSearchScope,
      focus: focus,
    );
    if ((searchString ?? '').isEmpty && asksFindClipboard) {
      if (_clipboard case final clipboard?) {
        final wasRevealed = state.isRevealed;
        return clipboard.read().then<void>(
          (text) {
            // Meanwhile the text can be gone, or the user has closed the box.
            if (_editor.hasOpenText && (state.isRevealed || !wasRevealed)) {
              begin(text.isEmpty ? searchString : text);
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            onUnexpectedError(error, stackTrace);
            if (_editor.hasOpenText) begin(searchString);
          },
        );
      }
    }
    begin(searchString);
  }

  void _begin({
    required FindArguments? arguments,
    required String? searchString,
    required bool revealsReplace,
    required bool updatesSearchScope,
    required FindField? focus,
  }) {
    final movedScopes = _model?.scopes;
    _disposeModel();
    final scopes = updatesSearchScope ? _selectedScopes : const <Range>[];
    state.change(
      searchString: searchString,
      replaceString: arguments?.replaceString,
      isRevealed: true,
      isReplaceRevealed: revealsReplace || arguments?.replaceString != null
          ? true
          : arguments != null || !state.isRevealed
          ? false
          : null,
      isRegex: arguments?.isRegex,
      wholeWord: arguments?.wholeWord,
      matchCase: arguments?.matchCase,
      preserveCase: arguments?.preserveCase,
      searchScope: scopes.isEmpty ? null : scopes,
      loop: _editor.getOption(.find).loop,
      moveCursor: false,
    );
    _model ??= FindModel(
      _editor,
      state,
      scopes: scopes.isEmpty ? movedScopes : null,
    );
    if (focus != null) _onDidAskForFocus.fire(focus);
  }

  /// The following ones return whether the box is open. Otherwise they do nothing.
  bool moveToNextMatch() => _do((model) => model.moveToNextMatch());
  bool moveToPrevMatch() => _do((model) => model.moveToPrevMatch());

  /// Moves to match [index], beginning with 0.
  bool moveToMatch(int index) => _do((model) => model.moveToMatch(index));
  bool replace() => _do((model) => model.replace());

  bool replaceAll() {
    if (_model != null && _editor.text.isTooLargeForHeapOperation) {
      _editor.services.notifications.warn(
        _kNls.localize(
          'too.large.for.replaceall',
          'The file is too large to perform a replace all operation.',
        ),
      );
      return false;
    }
    return _do((model) => model.replaceAll());
  }

  bool selectAllMatches() => _do((model) => model.selectAllMatches());

  /// Does [action] with the next match behind [position], or with the one before it. When
  /// the search goes on beside the editor, that is later, unless the user does something
  /// else before.
  void withMatchFrom(
    Position position,
    void Function(Range match) action, {
    required bool isNext,
  }) => _do((model) => model.withMatchFrom(position, action, isNext: isNext));

  /// Does [action] with all matches in the order of the text, at the same time as
  /// [withMatchFrom].
  void withAllMatches(void Function(List<Range> matches) action) =>
      _do((model) => model.withAllMatches(action));

  /// The parts of the text to search in, where they are now. Empty means all of it.
  List<Range> get scopes => _model?.scopes ?? state.searchScope;

  /// Searches again if the last time took too long.
  void searchAgain() => _do((model) => model.searchAgain());

  bool _do(void Function(FindModel model) action) {
    final model = _model;
    if (model == null) return false;
    action(model);
    return true;
  }

  /// Goes to the next or to the previous match, and opens the box if it is closed.
  FutureOr<void> findMatch({required bool isNext}) {
    final wasRevealed = state.isRevealed;
    if (_moves(isNext: isNext, wasRevealed: wasRevealed)) return null;

    final options = _editor.getOption(.find);
    void moveAgain() {
      if (!_moves(isNext: isNext, wasRevealed: wasRevealed) &&
          wasRevealed &&
          state.matchesCount == 0 &&
          state.searchString.isNotEmpty) {
        // The box has said it before, but the user asks again.
        _editor.announce(
          _kNls.localize('ariaSearchNoResult', "{0} found for '{1}'", [
            FindBox.noResults,
            state.searchString,
          ]),
        );
      }
    }

    final started = start(
      seed: state.searchString.isEmpty ? _seedOf(options) : .none,
      asksFindClipboard: true,
    );
    if (started is Future<void>) return started.then((_) => moveAgain());
    moveAgain();
  }

  static FindSeed _seedOf(EditorFindOptions options) =>
      options.seedSearchStringFromSelection == .never ? .none : .selection;

  /// Whether the cursor went to a match.
  bool _moves({required bool isNext, required bool wasRevealed}) {
    if (_model == null) return false;
    final before = _editor.selection;
    isNext ? moveToNextMatch() : moveToPrevMatch();
    if (_model case final model? when model.isSearching) {
      model.whenDone(() => _moves(isNext: isNext, wasRevealed: wasRevealed));
      return true;
    }
    if (state.status == .tookTooLong) {
      _editor.announce(FindBox.tookTooLong);
      return true;
    }
    if (_editor.selection == before) return false;
    _editor.pushUndoStop();
    if (wasRevealed &&
        focusedField == .find &&
        _editor.getOption(.find).closeOnResult) {
      close();
    }
    return true;
  }

  /// Goes to the next or to the previous place with what is selected, or with the word
  /// at the cursor.
  void findSelection({required bool isNext}) {
    if (getSelectionSearchString(_editor) case final text? when text != '') {
      setSearchString(text);
    }
    bool move() => isNext ? moveToNextMatch() : moveToPrevMatch();
    if (!move()) {
      start();
      move();
    }
  }

  /// Opens the box for a search that begins with the text at the cursor.
  FutureOr<void> _find() {
    final options = _editor.getOption(.find);
    return start(
      seed: _seedOf(options),
      asksFindClipboard: options.globalFindClipboard,
      focus: .find,
    );
  }

  FutureOr<void> _findAndReplace() {
    final options = _editor.getOption(.find);
    final selection = _editor.selection;
    final isInFind = focusedField == .find;
    final seeds =
        !selection.isEmpty &&
        selection.startLineNumber == selection.endLineNumber &&
        options.seedSearchStringFromSelection != .never &&
        !isInFind;
    return start(
      revealsReplace: true,
      seed: seeds ? .selection : .none,
      asksFindClipboard: options.seedSearchStringFromSelection != .never,
      // Without something to search for the user begins with that.
      focus: isInFind || seeds ? .replace : .find,
    );
  }

  FutureOr<void> _findWith(FindArguments arguments) {
    final options = _editor.getOption(.find);
    final hasSearchString = arguments.searchString != null;
    final started = start(
      seed: hasSearchString || state.searchString.isNotEmpty
          ? .none
          : _seedOf(options),
      asksFindClipboard: !hasSearchString,
      updatesSearchScope: arguments.findInSelection,
      focus: .find,
      arguments: arguments,
    );
    if (started is Future<void>) {
      return started.then((_) => tellFindClipboard());
    }
    tellFindClipboard();
  }

  void _findSelected() {
    start(seed: .selectedLines);
    tellFindClipboard();
  }

  /// Asks the user for the number of a match and goes there while it is typed.
  Future<void> _askForMatch(IQuickInputWithText quickInput) async {
    if (state.status != .done) return;
    if (state.matchesCount == 0) {
      _editor.services.notifications.warn(
        _kNls.localize(
          'findMatchAction.noResults',
          'No matches. Try searching for something else.',
        ),
      );
      return;
    }
    var marks = <String>[];
    void mark(List<ModelDeltaDecoration> decorations) =>
        _editor.changeDecorations(
          (accessor) => marks = accessor.deltaDecorations(marks, decorations),
        );
    final count = state.matchesCount;
    await quickInput.input(
      placeholder: _kNls.localize(
        'findMatchAction.inputPlaceHolder',
        'Type a number to go to a specific match (between 1 and {0})',
        [count],
      ),
      check: (value) {
        // Meanwhile the text can be gone.
        if (!_editor.hasOpenText) return null;
        final index = _indexOfMatch(value);
        if (index == null) {
          mark(const []);
          return _kNls.localize(
            'findMatchAction.inputValidationMessage',
            'Please type a number between 1 and {0}',
            [state.matchesCount],
          );
        }
        moveToMatch(index);
        if (state.currentMatch case final match?) {
          mark([
            .new(range: match, options: _chosenLines),
            .new(range: match, options: _chosenLinesAtScrollbar),
          ]);
        }
        return null;
      },
    );
    if (_editor.hasOpenText) mark(const []);
  }

  /// A negative number counts from the last one.
  int? _indexOfMatch(String value) {
    final digits = RegExp(r'^\s*([+-]?\d+)').firstMatch(value)?[1];
    final number = digits == null ? null : int.tryParse(digits);
    final count = state.matchesCount;
    return switch (number) {
      null || 0 => null,
      > 0 => number <= count ? number - 1 : null,
      _ => number >= -count ? count + number : null,
    };
  }

  static final _chosenLines = ModelDecorationOptions(
    description: 'find-match-quick-access-range-highlight',
    className: 'rangeHighlight',
    isWholeLine: true,
  );
  static final _chosenLinesAtScrollbar = ModelDecorationOptions(
    description: 'find-match-quick-access-range-highlight-overview',
    overviewRuler: ModelDecorationOverviewRulerOptions(
      color: ThemeDecorationColor(.new(kOverviewRulerRangeHighlight.id)),
      position: .full,
    ),
  );
}

/// What to search for, and how. What is null stays as it is, but the row to replace is
/// only shown with a [replaceString].
class const FindArguments({
  final String? searchString,
  final String? replaceString,
  final bool? isRegex,
  final bool? wholeWord,
  final bool? matchCase,
  final bool? preserveCase,
  final bool findInSelection = false,
});

class const _FindCommand(
  super.id,
  final FutureOr<void> Function(FindController controller) _run, {
  final bool Function(FindController controller)? when,
}) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) => switch (FindController.of(editor)) {
    null => false,
    final controller => when?.call(controller) ?? true,
  };

  @override
  FutureOr<void> run(ICommandEditor editor, void arguments, String source) {
    if (FindController.of(editor) case final controller?) {
      return _run(controller);
    }
  }
}

class const _FindWithArgumentsCommand(super.id)
    extends EditorCommand<FindArguments> {
  @override
  bool isEnabled(ICommandEditor editor) => FindController.of(editor) != null;

  @override
  ({FindArguments arguments})? parseArguments(Object? json) => switch (json) {
    null => (arguments: const FindArguments()),
    final Map<Object?, Object?> map => _parse(map),
    _ => null,
  };

  static ({FindArguments arguments})? _parse(Map<Object?, Object?> json) {
    final values = [
      json['searchString'],
      json['replaceString'],
      for (final name in const [
        ...['isRegex', 'matchWholeWord', 'isCaseSensitive', 'preserveCase'],
        'findInSelection',
      ])
        json[name],
    ];
    if (values case [
      final String? searchString,
      final String? replaceString,
      final bool? isRegex,
      final bool? wholeWord,
      final bool? matchCase,
      final bool? preserveCase,
      final bool? findInSelection,
    ]) {
      return (
        arguments: FindArguments(
          searchString: searchString,
          replaceString: replaceString,
          isRegex: isRegex,
          wholeWord: wholeWord,
          matchCase: matchCase,
          preserveCase: preserveCase,
          findInSelection: findInSelection ?? false,
        ),
      );
    }
    return null;
  }

  @override
  FutureOr<void> run(
    ICommandEditor editor,
    FindArguments arguments,
    String source,
  ) => FindController.of(editor)?._findWith(arguments);
}

/// The commands of the find box. They also work in an application that shows none.
abstract final class FindCommands {
  static const EditorCommand<void> find = _FindCommand('actions.find', _find);
  static const EditorCommand<FindArguments> findWithArguments =
      _FindWithArgumentsCommand('editor.actions.findWithArgs');
  static const EditorCommand<void> findSelected = _FindCommand(
    'actions.findWithSelection',
    _findSelected,
  );
  static const EditorCommand<void> findAndReplace = _FindCommand(
    'editor.action.startFindReplaceAction',
    _findAndReplace,
    when: _canReplace,
  );
  static const EditorCommand<void> nextMatch = _FindCommand(
    'editor.action.nextMatchFindAction',
    _nextMatch,
  );
  static const EditorCommand<void> previousMatch = _FindCommand(
    'editor.action.previousMatchFindAction',
    _previousMatch,
  );

  /// Needs an application whose [IQuickInputService] is an [IQuickInputWithText].
  static const EditorCommand<void> goToMatch = _FindCommand(
    'editor.action.goToMatchFindAction',
    _goToMatch,
    when: _canAskForMatch,
  );
  static const EditorCommand<void> nextSelectionMatch = _FindCommand(
    'editor.action.nextSelectionMatchFindAction',
    _nextSelectionMatch,
  );
  static const EditorCommand<void> previousSelectionMatch = _FindCommand(
    'editor.action.previousSelectionMatchFindAction',
    _previousSelectionMatch,
  );
  static const EditorCommand<void> close = _FindCommand(
    'closeFindWidget',
    _close,
    when: _isOpen,
  );
  static const EditorCommand<void> toggleMatchCase = _FindCommand(
    'toggleFindCaseSensitive',
    _toggleMatchCase,
  );
  static const EditorCommand<void> toggleWholeWord = _FindCommand(
    'toggleFindWholeWord',
    _toggleWholeWord,
  );
  static const EditorCommand<void> toggleRegex = _FindCommand(
    'toggleFindRegex',
    _toggleRegex,
  );
  static const EditorCommand<void> toggleFindInSelection = _FindCommand(
    'toggleFindInSelection',
    _toggleFindInSelection,
  );
  static const EditorCommand<void> togglePreserveCase = _FindCommand(
    'togglePreserveCase',
    _togglePreserveCase,
  );
  static const EditorCommand<void> replaceOne = _FindCommand(
    'editor.action.replaceOne',
    _replaceOne,
    when: _isOpen,
  );
  static const EditorCommand<void> replaceAll = _FindCommand(
    'editor.action.replaceAll',
    _replaceAll,
    when: _isOpen,
  );
  static const EditorCommand<void> selectAllMatches = _FindCommand(
    'editor.action.selectAllMatches',
    _selectAllMatches,
    when: _isOpen,
  );

  static bool _isOpen(FindController controller) => controller.state.isRevealed;
  static bool _canReplace(FindController controller) =>
      controller._editor.hasOpenText &&
      !controller._editor.getOption(.readOnly);
  static bool _canAskForMatch(FindController controller) =>
      _isOpen(controller) &&
      controller._editor.quickInput is IQuickInputWithText;

  static FutureOr<void> _find(FindController it) => it._find();
  static void _findSelected(FindController it) => it._findSelected();
  static FutureOr<void> _findAndReplace(FindController it) =>
      it._findAndReplace();
  static FutureOr<void> _nextMatch(FindController it) =>
      it.findMatch(isNext: true);
  static FutureOr<void> _previousMatch(FindController it) =>
      it.findMatch(isNext: false);
  static FutureOr<void> _goToMatch(FindController it) =>
      switch (it._editor.quickInput) {
        final IQuickInputWithText quickInput => it._askForMatch(quickInput),
        _ => null,
      };
  static void _nextSelectionMatch(FindController it) =>
      it.findSelection(isNext: true);
  static void _previousSelectionMatch(FindController it) =>
      it.findSelection(isNext: false);
  static void _close(FindController it) => it.close();
  static void _toggleMatchCase(FindController it) => it.toggleMatchCase();
  static void _toggleWholeWord(FindController it) => it.toggleWholeWord();
  static void _toggleRegex(FindController it) => it.toggleRegex();
  static void _toggleFindInSelection(FindController it) =>
      it.toggleSearchScope();
  static void _togglePreserveCase(FindController it) => it.togglePreserveCase();
  static void _replaceOne(FindController it) => it.replace();
  static void _replaceAll(FindController it) => it.replaceAll();
  static void _selectAllMatches(FindController it) => it.selectAllMatches();

  static const all = <EditorCommand<Object?>>[
    ...[find, findWithArguments, findSelected, findAndReplace],
    ...[nextMatch, previousMatch, goToMatch],
    ...[nextSelectionMatch, previousSelectionMatch, close],
    ...[toggleMatchCase, toggleWholeWord, toggleRegex, toggleFindInSelection],
    ...[togglePreserveCase, replaceOne, replaceAll, selectAllMatches],
  ];

  static const _weight = KeyBindingWeight.editorContrib;

  /// Before what else has the key while the box is open, such as Escape.
  static const _weightOfBox = _weight + 5;

  static bool _isInFindField(ICommandEditor editor) =>
      FindController.of(editor)?.focusedField == .find;
  static bool _isInReplaceField(ICommandEditor editor) =>
      FindController.of(editor)?.focusedField == .replace;

  static const keyBindings = [
    KeyBinding(
      find,
      [.new(.keyF, ctrlCmd: true)],
      weight: _weight,
      whileInWidget: true,
    ),
    KeyBinding(
      findSelected,
      [],
      mac: [.new(.keyE, ctrlCmd: true)],
      weight: _weight,
      whileInWidget: true,
    ),
    KeyBinding(
      findAndReplace,
      [.new(.keyH, ctrlCmd: true)],
      mac: [.new(.keyF, ctrlCmd: true, alt: true)],
      weight: _weight,
      whileInWidget: true,
    ),
    KeyBinding(
      nextMatch,
      [.new(.f3)],
      mac: [.new(.keyG, ctrlCmd: true), .new(.f3)],
      weight: _weight,
      whileInWidget: true,
    ),
    KeyBinding(
      nextMatch,
      [.new(.enter)],
      when: _isInFindField,
      weight: _weight,
      whileInWidget: true,
    ),
    KeyBinding(
      previousMatch,
      [.new(.f3, shift: true)],
      mac: [.new(.keyG, ctrlCmd: true, shift: true), .new(.f3, shift: true)],
      weight: _weight,
      whileInWidget: true,
    ),
    KeyBinding(
      previousMatch,
      [.new(.enter, shift: true)],
      when: _isInFindField,
      weight: _weight,
      whileInWidget: true,
    ),
    KeyBinding(
      nextSelectionMatch,
      [.new(.f3, ctrlCmd: true)],
      weight: _weight,
      whileInWidget: true,
    ),
    KeyBinding(
      previousSelectionMatch,
      [.new(.f3, ctrlCmd: true, shift: true)],
      weight: _weight,
      whileInWidget: true,
    ),
    KeyBinding(
      close,
      [.new(.escape), .new(.escape, shift: true)],
      weight: _weightOfBox,
      whileInWidget: true,
    ),
    KeyBinding(
      toggleMatchCase,
      [.new(.keyC, alt: true)],
      mac: [.new(.keyC, ctrlCmd: true, alt: true)],
      weight: _weightOfBox,
      whileInWidget: true,
    ),
    KeyBinding(
      toggleWholeWord,
      [.new(.keyW, alt: true)],
      mac: [.new(.keyW, ctrlCmd: true, alt: true)],
      weight: _weightOfBox,
      whileInWidget: true,
    ),
    KeyBinding(
      toggleRegex,
      [.new(.keyR, alt: true)],
      mac: [.new(.keyR, ctrlCmd: true, alt: true)],
      weight: _weightOfBox,
      whileInWidget: true,
    ),
    KeyBinding(
      toggleFindInSelection,
      [.new(.keyL, alt: true)],
      mac: [.new(.keyL, ctrlCmd: true, alt: true)],
      weight: _weightOfBox,
      whileInWidget: true,
    ),
    KeyBinding(
      togglePreserveCase,
      [.new(.keyP, alt: true)],
      mac: [.new(.keyP, ctrlCmd: true, alt: true)],
      weight: _weightOfBox,
      whileInWidget: true,
    ),
    KeyBinding(
      replaceOne,
      [.new(.digit1, ctrlCmd: true, shift: true)],
      weight: _weightOfBox,
      whileInWidget: true,
    ),
    KeyBinding(
      replaceOne,
      [.new(.enter)],
      when: _isInReplaceField,
      weight: _weightOfBox,
      whileInWidget: true,
    ),
    KeyBinding(
      replaceAll,
      [.new(.enter, ctrlCmd: true, alt: true)],
      weight: _weightOfBox,
      whileInWidget: true,
    ),
    KeyBinding(
      replaceAll,
      [],
      mac: [.new(.enter, ctrlCmd: true)],
      when: _isInReplaceField,
      weight: _weightOfBox,
      whileInWidget: true,
    ),
    KeyBinding(
      selectAllMatches,
      [.new(.enter, alt: true)],
      weight: _weightOfBox,
      whileInWidget: true,
    ),
  ];
}
