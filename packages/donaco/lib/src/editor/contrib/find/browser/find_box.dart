import 'dart:async';

import '../../../../base/common/async.dart';
import '../../../../base/common/errors.dart';
import '../../../../base/common/event.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../../base/common/platform.dart';
import '../../../../base/common/strings.dart';
import '../../../../nls.dart';
import '../../../browser/key_binding.dart';
import '../../../browser/view_parts/overlay_widgets/overlay_widgets.dart';
import '../../../browser/view_parts/view_zones/view_zones.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/core/range.dart';
import '../../../common/view_model_event_dispatcher.dart';
import 'field_history.dart';
import 'find_controller.dart';
import 'find_state.dart';

const _kNls = Nls('vs/editor/contrib/find/browser/findWidget');
const _kInputNls = Nls('vs/base/browser/ui/inputbox/inputBox');

/// What can be pressed in a [FindBox], in the order in which the key Tab goes through
/// it. The fields come behind the first one.
enum FindBoxButton(
  final String _key,
  final String _message, {
  final String? _commandId,
  final Nls _nls = _kNls,
}) {
  toggleReplace('label.toggleReplaceButton', 'Toggle Replace'),
  matchCase(
    'caseDescription',
    'Match Case',
    commandId: 'toggleFindCaseSensitive',
    nls: _togglesNls,
  ),
  wholeWord(
    'wordsDescription',
    'Match Whole Word',
    commandId: 'toggleFindWholeWord',
    nls: _togglesNls,
  ),
  regex(
    'regexDescription',
    'Use Regular Expression',
    commandId: 'toggleFindRegex',
    nls: _togglesNls,
  ),
  preserveCase(
    'label.preserveCaseToggle',
    'Preserve Case',
    commandId: 'togglePreserveCase',
    nls: Nls('vs/base/browser/ui/findinput/replaceInput'),
  ),
  previous(
    'label.previousMatchButton',
    'Previous Match',
    commandId: 'editor.action.previousMatchFindAction',
  ),
  next(
    'label.nextMatchButton',
    'Next Match',
    commandId: 'editor.action.nextMatchFindAction',
  ),
  inSelection(
    'label.toggleSelectionFind',
    'Find in Selection',
    commandId: 'toggleFindInSelection',
  ),
  close('label.closeButton', 'Close', commandId: 'closeFindWidget'),
  replace(
    'label.replaceButton',
    'Replace',
    commandId: 'editor.action.replaceOne',
  ),
  replaceAll(
    'label.replaceAllButton',
    'Replace All',
    commandId: 'editor.action.replaceAll',
  );

  static const _togglesNls = Nls(
    'vs/base/browser/ui/findinput/findInputToggles',
  );

  /// The name, and the last key of [bindings] that does the same.
  String labelIn(List<KeyBinding> bindings) {
    KeyBinding? found;
    for (final binding in bindings) {
      if (binding.command.id == _commandId &&
          binding.keysOn(operatingSystem).isNotEmpty &&
          binding.weight >= (found?.weight ?? 0)) {
        found = binding;
      }
    }
    final key = found?.keysOn(operatingSystem).first.labelOn(operatingSystem);
    final label = _nls.localize(_key, _message);
    return key == null ? label : '$label ($key)';
  }
}

/// The box to find and to replace in, without its look. It is there as long as it is
/// open, and stands in [CodeEditor.overlayWidgets] as [OverlayWidget.content].
///
/// What shows it reads all from here, asks again when [onDidChange] fires, and says
/// what the user does.
class FindBox(final CodeEditor editor, final FindController controller)
    extends Disposable {
  late final _widget = OverlayWidget(
    place: const .corner(.topRight),
    content: this,
  );
  late final _onDidChange = registerDisposable(Emitter<void>());
  late final _onDidHighlight = registerDisposable(Emitter<void>());
  late final _historyLater = RunOnceScheduler(
    _updateHistory,
    const Duration(milliseconds: 500),
  );

  bool _isDisposed = false;
  bool _isHistoryOld = false;
  bool _willAnnounce = false;
  late bool _hasSelection = _findSelection();
  FindField? _wantedFocus;

  /// What stands in the field and is not searched for yet, because the option
  /// `findOnType` is off.
  String? _draft;

  double _height = 0;
  ViewZone? _zone;
  double _zoneHeight = 0;

  this {
    registerDisposable(state.onDidChange.listen(_onStateChanged));
    registerDisposable(controller.onDidAskForFocus.listen(_askForFocus));
    registerDisposable(editor.onDidChangeCursor.listen(_onCursorChanged));
    registerDisposable(
      editor.onDidChangeOptions.listen((event) {
        if (event.hasChanged(.readOnly)) {
          if (editor.getOption(.readOnly)) {
            state.change(isReplaceRevealed: false, moveCursor: false);
          }
          _hasChanged();
        }
        if (event.hasChanged(.layoutInfo)) _hasChanged();
        if (event.hasChanged(.find)) {
          state.change(loop: editor.getOption(.find).loop, moveCursor: false);
        }
        if (event.hasChanged(.find) || event.hasChanged(.padding)) {
          _placeZone();
        }
      }),
    );
    registerDisposable(
      editor.onDidChangeText.listen((_) {
        // The zones have gone with the text.
        _zone = null;
        _placeZone();
        _hasSelection = _findSelection();
        _hasChanged();
      }),
    );
    registerDisposable(
      editor.onDidChangeWidgetFocus.listen((hasFocus) {
        if (hasFocus) controller.readFindClipboard().ignore();
      }),
    );
    editor.overlayWidgets.add(_widget);
  }

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    if (_isHistoryOld) _updateHistory();
    _historyLater.dispose();
    controller.focusedField = null;
    if (!editor.isDisposed) {
      editor.overlayWidgets.remove(_widget);
      _height = 0;
      _placeZone();
    }
    super.dispose();
  }

  /// Something of what it shows is another now.
  Event<void> get onDidChange => _onDidChange.event;

  /// The toggles for how to search should catch the eye.
  Event<void> get onDidHighlightOptions => _onDidHighlight.event;

  void highlightOptions() => _onDidHighlight.fire(null);

  FindReplaceState get state => controller.state;

  void _hasChanged() => _onDidChange.fire(null);

  void _onStateChanged(FindReplaceStateChangedEvent event) {
    if (event.has(.searchString)) _draft = null;
    if (event.updateHistory) {
      _isHistoryOld = true;
      _historyLater.schedule();
    }
    if (event.has(.searchString) ||
        event.has(.isRegex) ||
        event.has(.matchesCount) ||
        event.has(.matchesPosition) ||
        event.has(.status)) {
      _announceLater();
    }
    _hasChanged();
  }

  // region The fields

  /// Whether it has the row for the replacement.
  bool get showsReplace =>
      state.isReplaceRevealed && !editor.getOption(.readOnly);

  /// What stands in [field].
  String textOf(FindField field) => switch (field) {
    .find => _draft ?? state.searchString,
    .replace => state.replaceString,
  };

  /// What stands in [field] while it is empty.
  String placeholderOf(FindField field) {
    final label = labelOf(field);
    return controller.focusedField == field && !_historyOf(field).isEmpty
        ? label +
              _kInputNls.localize(
                'history.inputbox.hint.suffix.inparens',
                ' ({0} for history)',
                const ['⇅'],
              )
        : label;
  }

  /// What a screen reader calls [field].
  String labelOf(FindField field) => switch (field) {
    .find => _kNls.localize('label.find', 'Find'),
    .replace => _kNls.localize('label.replace', 'Replace'),
  };

  /// The user has changed what stands in [field].
  void type(FindField field, String text) {
    if (text == textOf(field)) return;
    switch (field) {
      case .replace:
        state.change(replaceString: text, moveCursor: false);
      case .find when editor.getOption(.find).findOnType:
        state.change(searchString: text, moveCursor: true);
      case .find:
        _draft = text;
        _hasChanged();
    }
  }

  /// Has to be called with the key Enter in the first field, before its command runs.
  void searchForDraft() {
    if (_draft case final draft?) {
      _draft = null;
      state.change(searchString: draft, moveCursor: true);
    } else {
      controller.searchAgain();
    }
  }

  /// What is wrong with the expression in the first field, or null.
  String? get fault {
    final text = textOf(.find);
    if (!state.isRegex || text.isEmpty) return null;
    if (state.status == .tookTooLong && _draft == null) return tookTooLong;
    try {
      createRegExp(text, isRegex: true, unicode: true);
      return null;
    } on FormatException catch (error) {
      // A browser says more around it: Illegal RegExp pattern (SyntaxError: … : …)
      final reason = _reasonOfBrowser.firstMatch(error.message)?[1];
      return _kNls.localize(
        // Not of VS Code, whose browser says it.
        'invalidExpression',
        'Invalid regular expression: {0}',
        [reason ?? error.message],
      );
    }
  }

  static final _reasonOfBrowser = RegExp(r': ([^:]*)\)$');

  /// The field that has the keyboard, which only what shows them knows.
  FindField? get focusedField => controller.focusedField;
  set focusedField(FindField? field) {
    if (field == controller.focusedField || _isDisposed) return;
    controller.focusedField = field;
    _hasChanged();
  }

  void _askForFocus(FindField field) {
    _wantedFocus = field;
    _hasChanged();
  }

  /// The field that should get the keyboard now, with all of its text selected. Only
  /// the first one who asks gets it.
  FindField? takeWantedFocus() {
    final field = _wantedFocus;
    _wantedFocus = null;
    return field;
  }

  /// Gives the keyboard back to the text.
  void leave() => editor.focus();

  // endregion

  // region What was typed before

  FieldHistory _historyOf(FindField field) => switch (field) {
    .find => controller.searches,
    .replace => controller.replacements,
  };

  void _updateHistory() {
    _isHistoryOld = false;
    _historyOf(.find).add(state.searchString);
    _historyOf(.replace).add(state.replaceString);
  }

  void showPrevious(FindField field) {
    if (_historyOf(field).previous(textOf(field)) case final text?) {
      type(field, text);
      editor.announce(text);
    }
  }

  void showNext(FindField field) {
    final text = _historyOf(field).next(textOf(field));
    type(field, text);
    editor.announce(
      text.isEmpty
          ? _kInputNls.localize('clearedInput', 'Cleared Input')
          : text,
    );
  }

  // endregion

  // region The count

  /// What a screen reader calls the box.
  static String get label =>
      _kNls.localize('label.findDialog', 'Find / Replace');

  static String get noResults =>
      _kNls.localize('label.noResults', 'No results');

  /// Not of VS Code, whose window stands still then.
  static String get tookTooLong => _kNls.localize(
    'expressionTookTooLong',
    'This expression takes too long.',
  );

  /// Which of how many matches it is.
  String get count {
    switch (state.status) {
      case .searching:
        return _kNls.localize('searching', 'Searching...');
      case .tookTooLong:
        // `fault` says it.
        return '';
      case .done || .begun:
    }
    final FindReplaceState(:matchesPosition, :matchesCount) = state;
    if (matchesCount == 0) return noResults;
    final position = matchesPosition == 0 ? '?' : '$matchesPosition';
    return _kNls.localize('label.matchesLocation', '{0} of {1}', [
      position,
      '$matchesCount${_hasMore ? '+' : ''}',
    ]);
  }

  bool get _hasMore => state.matchesCount >= kMatchesLimit;

  /// Explains [count], or is null.
  String? get countHint => _hasMore
      ? _kNls.localize(
          'title.matchesCountLimit',
          'Only the first {0} results are highlighted, but all find operations '
              'work on the entire text.',
          const [kMatchesLimit],
        )
      : null;

  /// Whether the matches, or those of just now, are known.
  bool get _hasCount => state.status == .done || state.status == .begun;

  bool get hasNoResults =>
      state.searchString.isNotEmpty && state.matchesCount == 0 && _hasCount;

  /// One time for all that comes of one key.
  void _announceLater() {
    if (_willAnnounce) return;
    _willAnnounce = true;
    scheduleMicrotask(() {
      _willAnnounce = false;
      // What stands there is not that of the search.
      if (!_isDisposed && state.status != .begun) {
        editor.announce(_announcement);
      }
    });
  }

  String get _announcement {
    if (fault case final fault?) {
      return _kInputNls.localize('alertErrorMessage', 'Error: {0}', [fault]);
    }
    if (state.status == .searching) return count;
    final FindReplaceState(:searchString, :currentMatch) = state;
    if (searchString.isEmpty) {
      return _kNls.localize('ariaSearchNoResultEmpty', '{0} found', [count]);
    }
    if (state.matchesCount == 0 || currentMatch == null) {
      return _kNls.localize('ariaSearchNoResult', "{0} found for '{1}'", [
        count,
        searchString,
      ]);
    }
    final Range(:startLineNumber, :startColumn) = currentMatch;
    final place = _kNls.localize(
      'ariaSearchNoResultWithLineNum',
      "{0} found for '{1}', at {2}",
      [count, searchString, '$startLineNumber:$startColumn'],
    );
    if (!editor.hasOpenText || startLineNumber > editor.text.lineCount) {
      return place;
    }
    final line = editor.text.getLineContent(startLineNumber);
    return '${line.length > _maxHeard ? line.substring(0, _maxHeard) : line}, '
        '$place';
  }

  /// Nobody listens to more of a line.
  static const _maxHeard = 1000;

  // endregion

  // region The buttons

  bool _findSelection() => editor.hasOpenText && !editor.selection.isEmpty;

  void _onCursorChanged(CursorStateChangedEvent event) {
    final hasSelection = !event.selections.first.isEmpty;
    if (hasSelection != _hasSelection) {
      _hasSelection = hasSelection;
      _hasChanged();
    }
  }

  bool isEnabled(FindBoxButton button) {
    final hasText = state.searchString.isNotEmpty;
    final hasMatches = hasText && state.matchesCount > 0;
    return switch (button) {
      // It is done when the matches are known.
      .previous || .next when state.status == .searching => true,
      .previous => hasMatches && state.canNavigateBack,
      .next => hasMatches && state.canNavigateForward,
      .inSelection => isOn(.inSelection) || _hasSelection,
      .replace || .replaceAll => showsReplace && hasText && _hasCount,
      .preserveCase => showsReplace,
      .toggleReplace => !editor.getOption(.readOnly),
      .matchCase || .wholeWord || .regex || .close => true,
    };
  }

  /// Whether what [button] stands for counts now. One that only does something is
  /// never on.
  bool isOn(FindBoxButton button) => switch (button) {
    .matchCase => state.matchCase,
    .wholeWord => state.wholeWord,
    .regex => state.isRegex,
    .preserveCase => state.preserveCase,
    .inSelection => state.searchScope.isNotEmpty,
    .toggleReplace => showsReplace,
    .previous || .next || .close || .replace || .replaceAll => false,
  };

  /// The name of [button] and its key.
  String labelOfButton(FindBoxButton button) =>
      controller.labelOfButton(button);

  void press(FindBoxButton button) {
    if (!isEnabled(button)) return;
    switch (button) {
      case .matchCase:
        state.change(matchCase: !state.matchCase, moveCursor: true);
      case .wholeWord:
        state.change(wholeWord: !state.wholeWord, moveCursor: true);
      case .regex:
        state.change(isRegex: !state.isRegex, moveCursor: true);
      case .preserveCase:
        state.change(preserveCase: !state.preserveCase, moveCursor: true);
      case .previous:
        _run(controller.findMatch(isNext: false));
      case .next:
        _run(controller.findMatch(isNext: true));
      case .inSelection:
        controller.toggleSearchScope();
      case .close:
        controller.close();
      case .replace:
        controller.replace();
      case .replaceAll:
        controller.replaceAll();
      case .toggleReplace:
        state.change(isReplaceRevealed: !showsReplace, moveCursor: false);
    }
  }

  static void _run(FutureOr<void> result) {
    if (result is Future<void>) {
      result.then<void>((_) {}, onError: onUnexpectedError);
    }
  }

  // endregion

  // region The place

  /// How high it is shown, in pixels of the editor. As much room is above the first
  /// line then, so that it can be read, if the option `addExtraSpaceOnTop` is on.
  ///
  /// The text stays where it is on the screen, unless [movesText] asks that it goes
  /// down, from under the box.
  void setHeight(double height, {bool movesText = false}) {
    if (height != _height && !_isDisposed) {
      _height = height;
      _placeZone(movesText: movesText);
    }
  }

  void _placeZone({bool movesText = false}) {
    if (!editor.hasOpenText) {
      _zone = null;
      return;
    }
    final height = editor.getOption(.find).addExtraSpaceOnTop
        ? _height - editor.getOption(.padding).top
        : 0.0;
    final old = _zone;
    if (old == null && height <= 0) return;
    final oldHeight = old == null ? 0.0 : _zoneHeight;
    final top = editor.scrollTop;
    editor.zones.changeZones((change) {
      if (height <= 0) {
        change.remove(old!);
        _zone = null;
      } else if (old != null) {
        change.update(old, height: .pixels(height));
      } else {
        _zone = change.add(
          ViewZone(afterLineNumber: 0, height: .pixels(height)),
        );
      }
    });
    _zoneHeight = height <= 0 ? 0 : height;
    if (!movesText) editor.scrollTo(top: top + _zoneHeight - oldHeight);
  }

  // endregion
}

/// Shows for a moment how the editor searches, after the user has changed it while the
/// [FindBox] is closed. It stands in [CodeEditor.overlayWidgets] as
/// [OverlayWidget.content].
class FindOptionsHint(final CodeEditor editor, final FindController controller)
    extends Disposable {
  late final _widget = OverlayWidget(
    place: const .corner(.topRight),
    content: this,
  );
  late final _endLater = registerDisposable(
    RunOnceScheduler(controller.hideOptionsHint, const Duration(seconds: 2)),
  );

  static const buttons = [
    FindBoxButton.matchCase,
    FindBoxButton.wholeWord,
    FindBoxButton.regex,
  ];

  this {
    editor.overlayWidgets.add(_widget);
    stay();
  }

  @override
  void dispose() {
    if (!editor.isDisposed) editor.overlayWidgets.remove(_widget);
    super.dispose();
  }

  Event<Object?> get onDidChange => controller.state.onDidChange;

  /// It is shown for a while again.
  void stay() {
    if (!_isUnderMouse) _endLater.schedule();
  }

  /// It does not go while the mouse is over it.
  bool get isUnderMouse => _isUnderMouse;
  bool _isUnderMouse = false;
  set isUnderMouse(bool value) {
    _isUnderMouse = value;
    value ? _endLater.cancel() : stay();
  }

  bool isOn(FindBoxButton button) => switch (button) {
    .matchCase => controller.state.matchCase,
    .wholeWord => controller.state.wholeWord,
    .regex => controller.state.isRegex,
    _ => false,
  };

  String labelOfButton(FindBoxButton button) =>
      controller.labelOfButton(button);

  void press(FindBoxButton button) => switch (button) {
    .matchCase => controller.toggleMatchCase(),
    .wholeWord => controller.toggleWholeWord(),
    .regex => controller.toggleRegex(),
    _ => null,
  };
}
