import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../../../base/common/platform.dart';
import '../../../../base/common/strings.dart';
import '../../../common/commands/replace_command.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/ranges/offset_range.dart';
import '../../../common/core/selection.dart';
import '../../../common/cursor/cursor_type_edit_operations.dart'
    show ReplacedText;
import '../../../common/editor_common.dart';
import '../../../common/model.dart';
import '../../../common/model/text_model.dart' show ModelDecorationOptions;
import '../../../common/view_model/view_model_impl.dart';
import '../../view/view_controller.dart';
import 'screen_reader_page.dart';

/// A piece of the text around the first cursor and what is selected in it, as the
/// input method of the system sees it. A line ends with `\n`.
typedef TextInputState = ({String text, int selectionStart, int selectionEnd});

/// What the system has done to [oldText]: [text] takes the place of what is
/// between [start] and [end], and the selection is a new one. If nothing takes
/// the place of nothing, only the selection has changed.
class const TextInputChange({
  required final String oldText,
  required final int start,
  required final int end,
  required final String text,
  required final int selectionStart,
  required final int selectionEnd,

  /// What an input method composes in the new text, or null.
  final OffsetRange? composing,
}) {
  /// The text after the change.
  String get newText => oldText.replaceRange(start, end, text);

  /// The same new text and selection from another change.
  TextInputChange _of(int start, int end, String text) => TextInputChange(
    oldText: oldText,
    start: start,
    end: end,
    text: text,
    selectionStart: selectionStart,
    selectionEnd: selectionEnd,
    composing: composing,
  );

  /// Whether only the selection has changed.
  bool get isMove => start == end && text.isEmpty;

  /// Whether the cursor stands at [offset] afterwards, and nothing is selected.
  bool _endsAt(int offset) =>
      selectionStart == offset && selectionEnd == offset;
}

/// How much of the text the system gets on each side of a selection, and at each
/// end of a long one.
const _kUsual = 1024;

/// What there is at least before a new piece is cut, unless the line ends.
const _kLeast = 256;

/// What there is at most.
const _kMost = 2048;

/// What there is at most on each side of a selection for a screen reader. 500
/// lines of code have less together; the system hears of all with each letter.
const _kMostInPage = 25000;

/// How long a change to a state can be on its way after the system got another one,
/// in milliseconds.
const _kLongestWay = 1000;

/// How many states are kept for that.
const _kMostStates = 16;

/// As the cursor itself has it.
const TrackedRangeStickiness _kStickiness = .alwaysGrowsWhenTypingAtEdges;

int _elapsedMilliseconds() => _clock.elapsedMilliseconds;
final _clock = Stopwatch()..start();

/// A state that the system has or had, and where it began in the text.
class _SentState(
  final TextInputState state, {

  /// Follows its first line in the model, or that of the cursor if it is a page. Null
  /// if the system has changed a state that the editor did not have any more: what it
  /// typed is elsewhere then.
  required final String? line,
  required final int? startColumn,

  /// See [_Piece.gap].
  required final int? gap,
}) {
  /// When it got another one, or null for the last one.
  int? replaceTime;
}

/// Where a part of the lines around the cursor is in the text.
typedef _Place = ({
  int startLineNumber,
  int startColumn,
  int endLineNumber,

  /// How many characters of the last line come behind it.
  int hiddenLength,
});

/// [state], and where it is in the text.
class const _Piece(
  final TextInputState state, {

  /// Null if it is a page for a screen reader.
  final _Place? place,

  /// Where it begins if it is one.
  final Position? pageStart,

  /// Where the middle of the selection is left out, or null if all of it is there.
  required final int? gap,

  /// What an input method composes in it. Empty when it has just begun, or when
  /// all of it is deleted again.
  final OffsetRange? composing,

  /// Where the cursor of the editor is, if the input method has it elsewhere, or
  /// has selected a part of what it composes: that is not shown as a selection.
  final int? cursor,

  /// Whether the input method has typed something. Until then it has at most marked
  /// a text that was there.
  final bool isTyped = false,
}) {
  bool get isPage => pageStart != null;

  int get selectionStart => cursor ?? state.selectionStart;
  int get selectionEnd => cursor ?? state.selectionEnd;

  bool get _hasComposition => !(composing?.isEmpty ?? true);
}

/// The class of a text that an input method composes.
const kCompositionClassName = 'edit-context-composition-secondary';

/// The class of the part of it that is chosen now.
const kChosenCompositionClassName = 'edit-context-composition-primary';

final _compositionDecoration = ModelDecorationOptions(
  description: 'textFormatDecoration',
  inlineClassName: kCompositionClassName,
);
final _chosenDecoration = ModelDecorationOptions(
  description: 'textFormatDecoration',
  inlineClassName: kChosenCompositionClassName,
);

/// A selection that follows the text until it is taken.
class _FollowedSelection(final ITextModel _model, final Selection _selection) {
  final _id = _model.setTrackedRange(
    null,
    _selection,
    .neverGrowsWhenTypingAtEdges,
  );

  /// The selection now, or null if the model has another text as a whole or none.
  Selection? take() {
    if (_model.isDisposed) {
      return null;
    }
    final range = _model.getTrackedRange(_id!);
    _model.setTrackedRange(_id, null, .neverGrowsWhenTypingAtEdges);
    return range == null
        ? null
        : Selection.fromRange(range, _selection.direction);
  }
}

/// Replaces [_range] and has [_cursor] afterwards, which follows the text.
class _ReplaceElsewhereCommand(
  final Range _range,
  final String _text,
  final Selection _cursor,
) implements ICommand {
  late final String _id;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    builder.addEditOperation(_range, _text);
    _id = builder.trackSelection(_cursor);
  }

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) => helper.getTrackedSelection(_id);

  @override
  bool get insertsAutoWhitespace => false;
}

/// Tells the system the text around the cursor, and turns what the system does to
/// it into typing. It has no connection to the system itself.
class EditContext(
  final ViewModel _viewModel,
  final ICommandDelegate _delegate, {

  /// Gives the system a new state in place of the one that it has.
  required final void Function(TextInputState state) _send,

  /// The time in milliseconds, from any start.
  final int Function() _now = _elapsedMilliseconds,

  /// Ends what the input method composes, which would go on otherwise. That takes
  /// a new connection to the system, for which [update] is called then.
  required final void Function() _stopInputMethod,

  /// Calls something when the system has told all that one key has done.
  required final void Function(void Function() callback) _runLater,

  /// Of how many lines a page is that the system gets for a screen reader. Without
  /// it, or if it gives null, the system gets the text around the cursor.
  final int? Function()? _linesPerPage,

  /// Whether the changes come from a browser. That tells each move of the cursor for
  /// a screen reader, and nothing of what the engine for Linux tells in a way of its
  /// own.
  final bool _isInBrowser = false,
}) {
  bool get _hasEngineForLinux => !_isInBrowser && operatingSystem == .linux;

  /// What the system has now, or null if that is not known.
  _Piece? _piece;

  /// What the system may have, the newest at the end: its changes to a state before
  /// the last one can still be on their way.
  final List<_SentState> _states = [];

  /// The version of the model for which it is known in which line the last state
  /// begins, and this line. After each letter it saves the search for it.
  ({int versionId, int lineNumber})? _lastLine;

  /// Whether an input method composes a text.
  bool get isComposing => _isComposing;
  bool _isComposing = false;

  /// What is composed, in the model, and the part of it that is chosen. Nothing
  /// while it is empty.
  List<String> _composition = const [];

  /// Where a text will be composed while there is none.
  Selection? _emptyComposition;

  /// Whether the system may not have told all that a key has done. A letter in
  /// Korean ends the composition of one syllable and begins that of the next one.
  /// A new state in between would end that too.
  bool get _isWaiting => _place != null;

  /// Follows the cursor while the editor waits.
  String? _place;

  /// Called when nothing is left of what the system knew: it has a new connection
  /// or none.
  void reset() {
    _stopWaiting();
    _endComposition();
    _piece = null;
    _forget(_states.length);
  }

  /// Gives the system the text and the selection, unless it has them already.
  ///
  /// An input method keeps what it has while it composes, also when a program
  /// changes the text around it: its changes count from the cursor. When the cursor
  /// goes away or the composed text is another one, that is the end of it.
  void update() {
    if (_isComposing) {
      if (_isCompositionInPlace) {
        return;
      }
      reset();
      _stopInputMethod();
      return;
    }
    if (_isWaiting) {
      if (_isCursorInPlace) {
        return;
      }
      // The user has clicked elsewhere: what follows is for that place.
      _stopWaiting();
    }
    final piece = _cutPiece();
    if (piece.state != _piece?.state) {
      _remember(piece.state, _startOf(piece), gap: piece.gap);
      _send(piece.state);
    }
    _piece = piece;
  }

  /// Does what the system did. Afterwards the system has what became of it, which
  /// can be something else: a second bracket, or nothing in a read-only editor.
  void apply(TextInputChange change) {
    if (change.composing != null) {
      _startComposition();
    }
    final piece = _piece;
    final isPresent = piece != null && change.oldText == piece.state.text;
    final TextInputChange corrected;
    ({TextInputState state, TextInputChange change})? typed;
    final leavesComposition =
        isPresent && piece.isPage && _leavesComposition(piece, change);
    if (leavesComposition) {
      corrected = change;
    } else if (piece != null &&
        piece._hasComposition &&
        (isPresent || change.composing != null)) {
      // What is composed takes the place of what was composed before, and not that
      // of the selection.
      corrected = isPresent
          ? _typeAgain(piece, _correctComposition(piece, change))
          : change;
    } else if (change.composing != null) {
      corrected = isPresent
          ? _typeAgain(piece, _correctBegin(piece, change))
          : change;
      typed = _findTyped(corrected);
    } else {
      final isHomeOrEnd = _isHomeOrEnd(change);
      final deletion = isHomeOrEnd ? null : _findDeletion(change);
      // A single character can also be typed late where the cursor was before.
      typed = isHomeOrEnd || deletion != null && _isLong(change.text)
          ? null
          : _findTyped(change);
      if (isHomeOrEnd ||
          // The engine for Linux tells of the cursor as it has it when a
          // composition ends. That is no wish of the user.
          _hasEngineForLinux &&
              change.isMove &&
              deletion == null &&
              // A text that is typed over the same text also ends so.
              !(isPresent && change._endsAt(piece.selectionEnd))) {
        _piece = null;
        // What follows with the same key counts from there.
        _remember(
          (
            text: change.oldText,
            selectionStart: change.selectionStart,
            selectionEnd: change.selectionEnd,
          ),
          isPresent ||
                  piece != null && piece.isPage && _isInLineOfCursor(change)
              ? _startOf(piece)
              : null,
          gap: null,
        );
        _endComposition();
        update();
        return;
      }
      corrected = typed == null ? deletion ?? change : change;
    }
    final meant = typed?.change ?? corrected;
    final late = typed == null && isPresent && !piece._hasComposition
        ? _findLate(piece, meant)
        : null;
    final isElsewhere =
        leavesComposition ||
        isPresent && piece.isPage && _isElsewhere(piece, meant);
    final page = isElsewhere ? _presentPageOf(piece) : null;
    if (isPresent &&
        isElsewhere == (page != null) &&
        !(piece.isPage &&
            !leavesComposition &&
            _isForOldPlace(piece, meant, late)) &&
        (late == null || _beginsAt(late, _startOf(piece))) &&
        (typed == null || typed.state == piece.state) &&
        // Of a long selection the system only has the ends: what another change would
        // leave of it is not known here.
        (piece.gap == null ||
            typed != null ||
            // An input method begins so, or with a text in the place of all of it.
            meant.isMove ||
            meant.composing != null &&
                meant.start <= piece.selectionStart &&
                piece.selectionEnd <= meant.end)) {
      final TextInputChange(:start, :end, :text, :composing) = meant;
      final state = (
        text: meant.newText,
        selectionStart: meant.selectionStart,
        selectionEnd: meant.selectionEnd,
      );
      final gap = meant.isMove ? piece.gap : null;
      _remember(state, _startOf(piece), gap: gap);
      final after = _piece = _Piece(
        state,
        place: piece.place,
        pageStart: piece.pageStart,
        gap: gap,
        composing: composing,
        // While nothing is composed yet, a selection is the one of the editor. A
        // text that takes its place has the cursor behind it.
        cursor:
            composing != null &&
                !composing.isEmpty &&
                (meant.selectionStart != meant.selectionEnd ||
                    piece.selectionStart != piece.selectionEnd)
            ? start + text.length
            : null,
        // Another composition can begin before a new piece is cut.
        isTyped: composing != null && (!meant.isMove || piece.isTyped),
      );
      if (page != null) {
        _changeElsewhere(page, meant);
      } else {
        final ITextModel(:versionId, :lineCount) = _viewModel.model;
        _type(piece, meant, isTyped: typed != null, isLate: late != null);
        if (_lastLine case (versionId: _, :final lineNumber)
            when !text.contains('\n') &&
                _viewModel.model.versionId == versionId + 1 &&
                _viewModel.model.lineCount == lineCount) {
          // A single edit, and no cursor has put in or taken out a line.
          _lastLine = (versionId: versionId + 1, lineNumber: lineNumber);
        }
      }
      if (piece.isPage && !_viewModel.isDisposed) {
        _followCursorOfPage(state, gap: gap);
      }
      if (meant.isMove && piece._hasComposition && !leavesComposition) {
        // The input method typed it again, and that is not told.
        _viewModel.revealAllCursors(kKeyboardSource, horizontally: true);
      }
      if (composing != null) {
        _markComposition(after, composing);
      }
      if (late != null) {
        // The system still has to hear of the newest state, and has that then.
        _piece = null;
      }
    } else {
      // The text or the cursor has changed since. What was typed is typed where
      // the cursor is now, but no other place is hit.
      _piece = null;
      final isInLine =
          piece != null &&
          piece.isPage &&
          !isPresent &&
          change.composing == null &&
          _isInLineOfCursor(corrected);
      final inLine = isInLine ? _changeInLine(piece, corrected) : null;
      _remember(
        (
          text: corrected.oldText.replaceRange(
            corrected.start,
            corrected.end,
            corrected.text,
          ),
          selectionStart: corrected.selectionStart,
          selectionEnd: corrected.selectionEnd,
        ),
        isInLine ? _startOf(piece) : null,
        gap: null,
      );
      if (typed != null) {
        _delegate.type(typed.change.text);
      } else if (inLine case (:final piece, :final change)?) {
        _type(
          piece,
          change,
          isTyped: false,
          isLate: change.end != piece.selectionEnd,
        );
      } else if (!isPresent &&
          corrected.start == corrected.end &&
          corrected.text.isNotEmpty) {
        // The state was one that it had long ago.
        _delegate.type(corrected.text);
      }
    }
    if (change.composing == null && _isComposing) {
      _endComposition();
      _waitForMore();
    } else if (_isWaiting) {
      _followCursor();
    }
    update();
  }

  void _waitForMore() {
    if (_viewModel.isDisposed) {
      return; // Who heard of the end of the composition has done that.
    }
    _followCursor();
    _runLater(() {
      if (_isWaiting && !_viewModel.isDisposed) {
        _stopWaiting();
        update();
      }
    });
  }

  void _stopWaiting() {
    if (_place case final place? when !_viewModel.model.isDisposed) {
      _viewModel.model.setTrackedRange(place, null, _kStickiness);
    }
    _place = null;
  }

  void _followCursor() => _place = _viewModel.model.setTrackedRange(
    _place,
    _viewModel.selection,
    _kStickiness,
  );

  /// Whether the cursor is where the system has left it, but for what a program has
  /// changed around it.
  bool get _isCursorInPlace {
    final selection = _viewModel.selection;
    final range = _viewModel.model.getTrackedRange(_place!);
    if (range == null) {
      return false; // The model has got another text as a whole.
    }
    return selection.isEmpty
        ? range.endPosition == selection.position
        : range.equalsRange(selection);
  }

  // ---- Composition

  void _startComposition() {
    if (!_isComposing) {
      _isComposing = true;
      _delegate.startComposition();
      _viewModel.onCompositionStart();
    }
  }

  void _endComposition() {
    if (_isComposing) {
      _isComposing = false;
      if (!_viewModel.model.isDisposed) {
        _viewModel.model.deltaDecorations(_composition, const []);
      }
      _composition = const [];
      if (!_viewModel.isDisposed) {
        _delegate.endComposition();
        _viewModel.onCompositionEnd();
      }
    }
  }

  /// Marks in the model what is composed in [piece], which the editor has just
  /// typed.
  void _markComposition(_Piece piece, OffsetRange composing) {
    _emptyComposition = composing.isEmpty ? _viewModel.selection : null;
    final Position(:lineNumber, :column) = _viewModel.selection.position;
    ModelDeltaDecoration mark(
      int start,
      int end,
      ModelDecorationOptions options,
    ) => ModelDeltaDecoration(
      range: Range(
        lineNumber,
        column + start - piece.selectionEnd,
        lineNumber,
        column + end - piece.selectionEnd,
      ),
      options: options,
    );
    final (text: _, :selectionStart, :selectionEnd) = piece.state;
    _composition = _viewModel.model.deltaDecorations(_composition, [
      if (!composing.isEmpty)
        mark(composing.start, composing.endExclusive, _compositionDecoration),
      if (!composing.isEmpty && selectionStart != selectionEnd)
        mark(selectionStart, selectionEnd, _chosenDecoration),
    ]);
  }

  /// Where the composed text is in the model, or null if there is none.
  Range? get compositionRange => switch (_composition) {
    [final id, ...] => _viewModel.model.getDecorationRange(id),
    [] => null,
  };

  /// Whether the composed text is still there and the cursor is in it.
  bool get _isCompositionInPlace {
    final model = _viewModel.model;
    if ((_piece, _composition) case (
      final _Piece piece && _Piece(composing: final composing?),
      [final id, ...],
    )) {
      final range = model.getDecorationRange(id);
      final Selection(:isEmpty, :position) = _viewModel.selection;
      return range != null &&
          isEmpty &&
          position.lineNumber == range.startLineNumber &&
          position.column - range.startColumn ==
              piece.selectionEnd - composing.start &&
          model.getValueInRange(range) == composing.substring(piece.state.text);
    }
    return _piece?.composing != null &&
        _emptyComposition == _viewModel.selection;
  }

  /// [change], with which an input method begins in [piece], as the system has made
  /// it: on Windows and Linux the text takes the place of the selection, and that
  /// is not told.
  static TextInputChange _correctBegin(_Piece piece, TextInputChange change) {
    final (text: _, :selectionStart, :selectionEnd) = piece.state;
    final TextInputChange(:start, :end, :text) = change;
    return start == end && start == selectionStart && text.isNotEmpty
        ? change._of(start, selectionEnd, text)
        : change;
  }

  /// [change] to a composed text as the system has made it to [piece].
  static TextInputChange _correctComposition(
    _Piece piece,
    TextInputChange change,
  ) {
    final _Piece(:state, composing: composing!) = piece;
    final (text: oldText, :selectionStart, :selectionEnd) = state;
    final TextInputChange(:start, :end) = change;
    // All of the composed text is new each time. When a part of it is selected, the
    // engine for macOS names only that part.
    final newComposing = change.composing;
    if (operatingSystem == .macintosh &&
        newComposing != null &&
        selectionStart < selectionEnd &&
        selectionStart + newComposing.length <= change.newText.length) {
      return change._of(
        composing.start,
        composing.endExclusive,
        change.newText.substring(
          selectionStart,
          selectionStart + newComposing.length,
        ),
      );
    }
    return change.isMove || !composing.containsRange(OffsetRange(start, end))
        ? change
        : change._of(
            composing.start,
            composing.endExclusive,
            change.newText.substring(
              composing.start,
              change.newText.length - (oldText.length - composing.endExclusive),
            ),
          );
  }

  /// [change] with the text that is composed if it names none, because it is the
  /// same as before, and the cursor of the editor has to go to another place. A
  /// move alone is not in the step for undo, and redo would leave the cursor where
  /// it was before.
  static TextInputChange _typeAgain(_Piece piece, TextInputChange change) {
    final TextInputChange(:oldText, :selectionStart, :selectionEnd) = change;
    final composing = change.composing ?? piece.composing;
    final isCursor =
        selectionStart == selectionEnd &&
        piece.selectionStart == piece.selectionEnd;
    return composing == null ||
            !change.isMove ||
            // A text that is only marked would come to the other cursors too.
            isCursor && !piece.isTyped ||
            isCursor && selectionEnd == piece.selectionEnd
        ? change
        : change._of(
            composing.start,
            composing.endExclusive,
            composing.substring(oldText),
          );
  }

  // ---- Typing

  /// The states with [text] to which a change can have been made, the newest first.
  Iterable<_SentState> _sentStatesOf(String text) {
    final now = _now();
    return _states.reversed.where(
      (sent) =>
          sent.state.text == text &&
          now - (sent.replaceTime ?? now) <= _kLongestWay,
    );
  }

  /// The states of [_sentStatesOf].
  Iterable<TextInputState> _statesOf(String text) =>
      _sentStatesOf(text).map((sent) => sent.state);

  /// Whether [text] has more than one character. Nobody types that at once where it
  /// is there already.
  static bool _isLong(String text) =>
      text.isNotEmpty &&
      getCharContainingOffset(text, 0).endOffset < text.length;

  /// Whether the engine for Linux has moved the cursor itself, for a Home or End
  /// that no command took. It tells that as if the whole text were typed in the
  /// place of the selection.
  ///
  /// At the begin of the text End looks like typing. It is that when the text is a
  /// single character.
  bool _isHomeOrEnd(TextInputChange change) {
    if (!_hasEngineForLinux) {
      return false;
    }
    final TextInputChange(:oldText, :start, :end, :text, :isMove) = change;
    final isLong = _isLong(oldText);
    for (final state in _statesOf(oldText)) {
      final (text: _, :selectionStart, :selectionEnd) = state;
      final typed = _restore(change, state);
      final isWholeText = isMove
          ? isLong && selectionStart == 0 && selectionEnd == oldText.length
          : selectionStart <= start &&
                end <= selectionEnd &&
                oldText.substring(selectionStart, start) +
                        text +
                        oldText.substring(end, selectionEnd) ==
                    oldText;
      if (isWholeText && (isLong && selectionStart == 0 || typed == null)) {
        return true;
      }
      if (typed != null) {
        // The newest state that explains it is the one that it was.
        return false;
      }
    }
    return false;
  }

  /// The deletion that [change] can stand for, or null.
  ///
  /// On Linux an input method can delete characters around the cursor. The engine
  /// does not name them, and tells the whole new text as if it were typed at the
  /// begin of the old one.
  TextInputChange? _findDeletion(TextInputChange change) {
    final TextInputChange(:oldText, :start, :end, :text, selectionEnd: cursor) =
        change;
    final length = oldText.length - text.length;
    if (!_hasEngineForLinux || start != 0 || end != 0 || length <= 0) {
      return null;
    }
    final states = <TextInputState>[];
    for (final state in _statesOf(oldText)) {
      states.add(state);
      if (_restore(change, state) != null) {
        // It was typed there, so the states before say nothing about it.
        break;
      }
    }
    if (change.isMove &&
        // Only a cursor behind the text can have deleted all of it, and is at the
        // begin then. Of a longer text it could also have been there before.
        (cursor != 0 ||
            states.firstOrNull?.selectionEnd != oldText.length ||
            _isLong(oldText) &&
                states.any((state) => state.selectionEnd == 0))) {
      return null;
    }
    bool isWithout(int start) =>
        start <= text.length &&
        oldText.replaceRange(start, start + length, '') == text;
    if ((states.isEmpty ||
            states.any((state) => cursor <= state.selectionEnd)) &&
        isWithout(cursor)) {
      return change._of(cursor, cursor + length, '');
    }
    // Behind the cursor, and not next to it
    final common = commonPrefixLength(oldText, text);
    return states.any((state) => cursor == state.selectionEnd) &&
            isWithout(common)
        ? change._of(common, common + length, '')
        : null;
  }

  /// [change] if it puts a text in the place of the selection, as typing does, and
  /// the state that had this selection: the present one or, when the change comes
  /// late, one before.
  ({TextInputState state, TextInputChange change})? _findTyped(
    TextInputChange change,
  ) {
    final piece = _piece;
    ({TextInputState state, TextInputChange change})? shortened;
    for (final _SentState(:state, :gap) in _sentStatesOf(change.oldText)) {
      final isPresent = state == piece?.state;
      if (change.isMove &&
          (!isPresent || gap != null || _isInBrowser && piece!.isPage)) {
        // It may be no more than that. A letter over the same letter is lost when it
        // comes late, but none is typed that nobody has typed.
        break;
      }
      if (gap != null && gap < change.start) {
        // Nobody has typed the begin of a long selection and the sign for the rest.
        continue;
      }
      if (_restore(change, state) case final restored?) {
        final typed = (state: state, change: restored);
        if (isPresent ||
            change.start == state.selectionStart &&
                change.end == state.selectionEnd) {
          return typed;
        }
        // A letter behind the same text is more likely than all of it again.
        shortened ??= typed;
      }
      if (isPresent &&
          state.selectionStart == state.selectionEnd &&
          change.end == state.selectionStart) {
        // An accent for the letter before the cursor, though that was selected too.
        break;
      }
    }
    return shortened;
  }

  /// [change] as the system made it if it was typed over what is selected in
  /// [state], otherwise null.
  ///
  /// Flutter leaves out what the typed text and the selection have in common at
  /// the begin. A "to" in the place of a selected "t" is only an "o" behind it, a
  /// "t" in the place of "to" deletes an "o", and a "t" in the place of a "t" only
  /// moves the cursor. It names no other part of the selection.
  static TextInputChange? _restore(
    TextInputChange change,
    TextInputState state,
  ) {
    final (text: oldText, :selectionStart, :selectionEnd) = state;
    final TextInputChange(:start, :end) = change;
    if (oldText != change.oldText ||
        !change.isMove &&
            (end != selectionEnd ||
                start < selectionStart ||
                start > selectionStart &&
                    start != end &&
                    change.text.isNotEmpty)) {
      return null;
    }
    final text = change.isMove
        ? oldText.substring(selectionStart, selectionEnd)
        : oldText.substring(selectionStart, start) +
              change.text +
              oldText.substring(end, selectionEnd);
    return text.isNotEmpty && change._endsAt(selectionStart + text.length)
        ? change._of(selectionStart, selectionEnd, text)
        : null;
  }

  /// The state before that of [piece] for whose cursor [change] was made, or null if
  /// it was made for that of [piece] or for none.
  ///
  /// An input method replaces what is before its cursor, or what is selected.
  /// What is dictated can be elsewhere.
  _SentState? _findLate(_Piece piece, TextInputChange change) {
    if (change.isMove) {
      return null;
    }
    return change.end == piece.selectionEnd
        ? null
        : _sentStatesOf(
            change.oldText,
          ).firstWhereOrNull((sent) => change.end == sent.state.selectionEnd);
  }

  /// Forgets the [count] oldest states.
  void _forget(int count) {
    for (var i = 0; i < count; i++) {
      _release(_states[i].line, _states.elementAtOrNull(i + 1));
    }
    _states.removeRange(0, count);
  }

  /// Lets go of [line] if [next] does not have it too, the state beside the one that
  /// had it. No other one can.
  void _release(String? line, _SentState? next) {
    if (line != null && line != next?.line) {
      _viewModel.model.setTrackedRange(
        line,
        null,
        .neverGrowsWhenTypingAtEdges,
      );
    }
  }

  /// Where [piece] begins now, or the line of the cursor if it is a page. A program
  /// can have changed what is above it.
  Position _startOf(_Piece piece) => Position(
    _viewModel.selection.startLineNumber,
    piece.place?.startColumn ?? 1,
  );

  /// Whether what [sent] has the text of begins at [start] now.
  bool _beginsAt(_SentState sent, Position start) {
    final _SentState(:line, :startColumn) = sent;
    if (line == null || startColumn != start.column) {
      return false;
    }
    final model = _viewModel.model;
    final lineNumber = switch (_lastLine) {
      (:final versionId, :final lineNumber)
          when sent == _states.last && versionId == model.versionId =>
        lineNumber,
      _ => model.getTrackedRange(line)?.startLineNumber,
    };
    return lineNumber == start.lineNumber;
  }

  void _remember(TextInputState state, Position? start, {required int? gap}) {
    final last = _states.lastOrNull;
    final isInPlace = last != null && start != null && _beginsAt(last, start);
    final model = _viewModel.model;
    _lastLine = start == null
        ? null
        : (versionId: model.versionId, lineNumber: start.lineNumber);
    if (isInPlace && last.state == state && last.gap == gap) {
      return;
    }
    final now = _now();
    last?.replaceTime = now;
    var oldCount = _states.length == _kMostStates ? 1 : 0;
    while (oldCount < _states.length &&
        now - _states[oldCount].replaceTime! > _kLongestWay) {
      oldCount++;
    }
    _forget(oldCount);
    if (last != null && last.state.text == state.text) {
      // Only the cursor has moved. A page is not kept once for each step.
      state = (
        text: last.state.text,
        selectionStart: state.selectionStart,
        selectionEnd: state.selectionEnd,
      );
    }
    _states.add(
      _SentState(
        state,
        line: start == null
            ? null
            : isInPlace
            ? last.line
            : model.setTrackedRange(
                null,
                Range.fromPositions(start),
                .neverGrowsWhenTypingAtEdges,
              ),
        startColumn: start?.column,
        gap: gap,
      ),
    );
  }

  void _type(
    _Piece piece,
    TextInputChange change, {
    required bool isTyped,
    required bool isLate,
  }) {
    final _Piece(:selectionStart, :selectionEnd) = piece;
    final hasSelection = selectionStart != selectionEnd;
    if (change.isMove) {
      if (!hasSelection && !change._endsAt(selectionStart)) {
        _delegate.compositionType(
          '',
          replacePrevCharCount: 0,
          replaceNextCharCount: 0,
          positionDelta: change.selectionEnd - selectionStart,
        );
      }
      return;
    }
    final TextInputChange(:oldText, :start, :end) = change;
    // The editor replaces the selection as a whole, and all from there to the
    // change.
    final text = [
      oldText.substring(math.min(selectionStart, start), start),
      change.text,
      oldText.substring(end, math.max(end, selectionEnd)),
    ].join();
    final before = oldText.substring(
      math.min(start, selectionStart),
      selectionStart,
    );
    final after = oldText.substring(selectionEnd, math.max(end, selectionEnd));
    if (hasSelection && (before.isNotEmpty || after.isNotEmpty)) {
      return; // As upstream, see typeComposition. So no other cursor gets it.
    }
    // Since a late change the user has moved the cursor, and it stays there. But an
    // input method on Linux types where it has just deleted something.
    final newEnd = start + change.text.length;
    final cursor = !isLate || change.text.isEmpty || text.contains('\n')
        ? change.selectionEnd
        : selectionStart < end
        ? math.min(selectionStart, newEnd)
        : selectionStart - end + newEnd;
    final positionDelta =
        hasSelection || change.selectionStart != change.selectionEnd
        ? 0
        : cursor - (math.min(selectionStart, start) + text.length);
    // What replaces a part of the selection says nothing of another one.
    final selected = isTyped || change.composing != null
        ? ''
        : oldText.substring(selectionStart, selectionEnd);
    if (before.isNotEmpty ||
        after.isNotEmpty ||
        selected.isNotEmpty ||
        positionDelta != 0) {
      _delegate.compositionType(
        text,
        replacePrevCharCount: before.length,
        replaceNextCharCount: after.length,
        positionDelta: positionDelta,
        // A single cursor is where the system knows the text, but for what a program
        // changes while the system is left alone.
        replaced:
            _viewModel.selections.length == 1 && !_isComposing && !_isWaiting
            ? null
            : ReplacedText(
                before: before,
                after: after,
                selected: selected,
                // macOS makes a full stop of two spaces. Where the first one is
                // not, the user has typed the second one.
                otherwise:
                    operatingSystem == .macintosh &&
                        before == ' ' &&
                        after.isEmpty &&
                        text == '. '
                    ? ' '
                    : '',
              ),
      );
    } else if (text.isNotEmpty) {
      _delegate.type(text);
    }
  }

  // ---- A page

  /// Whether [change] ends a composition by going to another line of the page, as a
  /// click does in a browser.
  static bool _leavesComposition(_Piece piece, TextInputChange change) =>
      change.composing == null &&
      piece._hasComposition &&
      _leavesLine(
        piece,
        change.isMove
            ? change._of(change.selectionStart, change.selectionEnd, '')
            : change,
      );

  /// Whether [change] reaches another line than that of the cursor in [piece].
  static bool _leavesLine(_Piece piece, TextInputChange change) {
    bool hasLineBreak(int from, int to) =>
        from < to && change.oldText.substring(from, to).contains('\n');
    return hasLineBreak(change.start, piece.selectionStart) ||
        hasLineBreak(piece.selectionEnd, change.end);
  }

  /// Whether [change] to the page [piece] is none that an input method makes: it
  /// moves the cursor, selects, or changes another line or only a part of what is
  /// selected.
  static bool _isElsewhere(_Piece piece, TextInputChange change) =>
      change.composing == null &&
      !piece._hasComposition &&
      (change.isMove
          ? change.selectionStart != piece.selectionStart ||
                change.selectionEnd != piece.selectionEnd
          : _leavesLine(piece, change) ||
                piece.selectionStart != piece.selectionEnd &&
                    (change.start != piece.selectionStart ||
                        change.end != piece.selectionEnd));

  /// Whether [change] to the page [piece] was made for a cursor that is elsewhere
  /// since, that of [late] or of a composition. The text of the page is the same then.
  static bool _isForOldPlace(
    _Piece piece,
    TextInputChange change,
    _SentState? late,
  ) {
    final TextInputChange(:start, :end, :isMove) = change;
    return !isMove &&
        !(piece.composing?.containsRange(OffsetRange(start, end)) ?? false) &&
        (_isElsewhere(piece, change)
            ? late != null
            : _leavesLine(piece, change));
  }

  /// Whether the cursor is in the line where the system had it when it made [change]
  /// to a page.
  bool _isInLineOfCursor(TextInputChange change) {
    final states = _sentStatesOf(change.oldText);
    // A move names no place of the text but the cursor.
    final end = change.isMove ? change.selectionEnd : change.end;
    final sent =
        states.firstWhereOrNull((sent) => sent.state.selectionEnd == end) ??
        states.firstOrNull;
    return switch (sent?.line) {
      final line? =>
        _viewModel.model.getTrackedRange(line)?.startLineNumber ==
            _viewModel.selection.startLineNumber,
      null => false,
    };
  }

  /// [change] as one to the line of the cursor, if it replaces something in that and
  /// the line is still the same: all else of the page can be another text since.
  ({_Piece piece, TextInputChange change})? _changeInLine(
    _Piece page,
    TextInputChange change,
  ) {
    final TextInputChange(:oldText, :start, :end) = change;
    final selection = _viewModel.selection;
    if (start == end ||
        selection.startLineNumber != selection.endLineNumber ||
        oldText.substring(start, end).contains('\n') ||
        !_statesOf(oldText).any((state) => state.selectionEnd == end)) {
      return null;
    }
    final from = start == 0 ? 0 : oldText.lastIndexOf('\n', start - 1) + 1;
    final to = switch (oldText.indexOf('\n', end)) {
      -1 => oldText.length,
      final to => to,
    };
    final text = oldText.substring(from, to);
    // The page can begin within a line that is wrapped or long.
    final hiddenLength = switch (page.pageStart) {
      Position(:final lineNumber, :final column)
          when from == 0 && lineNumber == selection.startLineNumber =>
        column - 1,
      _ => 0,
    };
    final line = _viewModel.model.getLineContent(selection.startLineNumber);
    if (hiddenLength > selection.startColumn - 1 ||
        text != line.substring(hiddenLength)) {
      return null;
    }
    return (
      piece: _Piece((
        text: text,
        selectionStart: selection.startColumn - 1 - hiddenLength,
        selectionEnd: selection.endColumn - 1 - hiddenLength,
      ), gap: null),
      change: TextInputChange(
        oldText: text,
        start: start - from,
        end: end - from,
        text: change.text,
        selectionStart: change.selectionStart - from,
        selectionEnd: change.selectionEnd - from,
      ),
    );
  }

  /// Lets the last state follow the line in which the cursor is after a change, if
  /// it is still [state].
  void _followCursorOfPage(TextInputState state, {required int? gap}) {
    final last = _states.lastOrNull;
    final start = Position(_viewModel.selection.startLineNumber, 1);
    if (last != null && last.state == state && !_beginsAt(last, start)) {
      _states.removeLast();
      _lastLine = null;
      _release(last.line, _states.lastOrNull);
      _remember(state, start, gap: gap);
    }
  }

  /// Makes [change] to [page] in the text, for one cursor and as one step for undo.
  void _changeElsewhere(ScreenReaderPage page, TextInputChange change) {
    final model = _viewModel.model;
    final TextInputChange(:start, :end, :text) = change;
    final named = change.isMove
        ? page.selectionBetween(change.selectionStart, change.selectionEnd)
        : page.selectionBetween(start, end);
    // Where the system has its cursor then, if that is not behind the new text.
    int offsetBefore(int offset) => offset <= start
        ? offset
        : math.max(end, offset - text.length + end - start);
    final cursor =
        change.isMove ||
            start <= change.selectionEnd &&
                change.selectionEnd <= start + text.length
        ? null
        : page.selectionBetween(
            offsetBefore(change.selectionStart),
            offsetBefore(change.selectionEnd),
          );
    // The end of a composition can close a quote, which moves what is behind it.
    final namedPlace = _FollowedSelection(model, named);
    final cursorPlace = cursor == null
        ? null
        : _FollowedSelection(model, cursor);
    _endComposition();
    final target = namedPlace.take();
    final selection = cursorPlace?.take();
    // Null if the model is gone, or has got another text as a whole.
    if (target == null || _viewModel.isDisposed) {
      return;
    }
    model.pushStackElement();
    if (change.isMove) {
      _viewModel
        ..setSelections(kKeyboardSource, [target])
        ..revealAllCursors(kKeyboardSource, horizontally: true);
    } else if (!_viewModel.cursorConfig.readOnly) {
      _viewModel.executeCommand(
        selection == null
            ? ReplaceCommand(target, text)
            : _ReplaceElsewhereCommand(target, text, selection),
        kKeyboardSource,
      );
      if (!model.isDisposed) {
        model.pushStackElement();
      }
    }
  }

  ScreenReaderPage _cutPage(int linesPerPage) => .of(
    _viewModel,
    _viewModel.primaryCursorState.viewState.selection,
    modelSelection: _viewModel.selection,
    linesPerPage: linesPerPage,
    maximumLength: _kMostInPage,
    lengthStep: _kMostInPage ~/ 2,
  );

  /// The page that the text has now, if [piece] is still the same. It is not while
  /// the system may tell more of a key, when a program changes the text then.
  ScreenReaderPage? _presentPageOf(_Piece piece) {
    if (_linesPerPage?.call() case final linesPerPage?) {
      final page = _cutPage(linesPerPage);
      return page.text == piece.state.text && page.start == piece.pageStart
          ? page
          : null;
    }
    return null;
  }

  _Piece _cutPiece() {
    if (_linesPerPage?.call() case final linesPerPage?) {
      final page = _cutPage(linesPerPage);
      final ScreenReaderPage(:anchorOffset, :cursorOffset) = page;
      return _Piece(
        (
          text: page.text,
          selectionStart: math.min(anchorOffset, cursorOffset),
          selectionEnd: math.max(anchorOffset, cursorOffset),
        ),
        pageStart: page.start,
        gap: page.gapOffset,
      );
    }
    final model = _viewModel.model;
    final selection = _viewModel.selection;
    final Selection(
      :startLineNumber,
      :startColumn,
      :endLineNumber,
      :endColumn,
    ) = selection;
    final previous = _piece?.place;

    // The same place as before for as long as that goes: then a letter in a long
    // line leaves the system with what it has.
    final shownBefore = _choose(
      startColumn - 1,
      previous != null && previous.startLineNumber == startLineNumber
          ? startColumn - previous.startColumn
          : null,
    );
    final before = model.getValueInRange(
      Range(
        startLineNumber,
        startColumn - shownBefore,
        startLineNumber,
        startColumn,
      ),
      .lf,
    );

    final maxColumn = model.getLineMaxColumn(endLineNumber);
    final lengthAfter = maxColumn - endColumn;
    final shownAfter = _choose(
      lengthAfter,
      previous != null && previous.endLineNumber == endLineNumber
          ? lengthAfter - previous.hiddenLength
          : null,
    );
    final after = model.getValueInRange(
      Range(endLineNumber, endColumn, endLineNumber, endColumn + shownAfter),
      .lf,
    );

    final (selected, :gap) = _readSelection(selection);
    return _Piece(
      (
        text: '$before$selected$after',
        selectionStart: before.length,
        selectionEnd: before.length + selected.length,
      ),
      place: (
        startLineNumber: startLineNumber,
        startColumn: startColumn - before.length,
        endLineNumber: endLineNumber,
        hiddenLength: lengthAfter - after.length,
      ),
      gap: gap == null ? null : before.length + gap,
    );
  }

  /// How many of [length] characters are shown, which were [previous] before.
  static int _choose(int length, int? previous) => switch (previous) {
    _ when length <= _kMost => length,
    final previous? when previous >= _kLeast && previous <= _kMost => previous,
    _ => _kUsual,
  };

  /// The text of [selection], or only its two ends if it is long.
  (String, {int? gap}) _readSelection(Selection selection) {
    final model = _viewModel.model;
    if (model.getValueLengthInRange(selection, .lf) <= _kMost) {
      return (model.getValueInRange(selection, .lf), gap: null);
    }
    final Position start = selection.startPosition;
    final Position end = selection.endPosition;
    final head = Range.fromPositions(
      start,
      model.modifyPosition(start, _kUsual),
    );
    final tail = Range.fromPositions(model.modifyPosition(end, -_kUsual), end);
    final first = model.getValueInRange(head, .lf);
    return ('$first${model.getValueInRange(tail, .lf)}', gap: first.length);
  }
}
