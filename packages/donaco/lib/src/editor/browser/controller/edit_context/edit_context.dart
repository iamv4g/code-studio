import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../../../base/common/platform.dart';
import '../../../../base/common/strings.dart';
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

  /// Whether it is right before or behind the cursor of [state], as what an input
  /// method does, or takes the place of the selection.
  bool _isAtCursor(TextInputState state) =>
      start == state.selectionStart || end == state.selectionEnd;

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

  /// Follows its first line in the model. Null if the system has changed a state that
  /// the editor did not have any more: what it typed is elsewhere then.
  required final String? line,
  required final int startColumn,
}) {
  /// When it got another one, or null for the last one.
  int? replaceTime;
}

/// [state], and where it is in the text.
class const _Piece(
  final TextInputState state, {
  required final int startLineNumber,
  required final int startColumn,
  required final int endLineNumber,

  /// How many characters of the last line come behind it.
  required final int hiddenLength,

  /// Whether the middle of the selection is left out.
  required final bool isShortened,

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
}) {
  /// What the system has now, or null if that is not known.
  _Piece? _piece;

  /// What the system may have, the newest at the end: its changes to a state before
  /// the last one can still be on their way. A change to the last one tells that it
  /// has none before that any more.
  final List<_SentState> _states = [];

  /// Whether the last change was surely one to the last state.
  bool _isSure = true;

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
    _forget((_) => true);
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
      _remember(piece.state, _startOf(piece));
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
    if ((piece?._hasComposition ?? false) &&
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
          operatingSystem == .linux &&
              change.isMove &&
              deletion == null &&
              // A text that is typed over the same text also ends so.
              !(isPresent && change._endsAt(piece.selectionEnd))) {
        _piece = null;
        // What follows with the same key counts from there.
        _remember((
          text: change.oldText,
          selectionStart: change.selectionStart,
          selectionEnd: change.selectionEnd,
        ), isPresent ? _startOf(piece) : null);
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
    if (isPresent &&
        (late == null || _beginsAt(late, _startOf(piece))) &&
        (typed == null || typed.state == piece.state) &&
        // Of a long selection the system only has the ends: what another change would
        // leave of it is not known here.
        (!piece.isShortened ||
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
      final newest = _states.lastOrNull?.state;
      _forgetBefore(meant);
      _remember(state, _startOf(piece));
      final after = _piece = _Piece(
        state,
        startLineNumber: piece.startLineNumber,
        startColumn: piece.startColumn,
        endLineNumber: piece.endLineNumber,
        hiddenLength: piece.hiddenLength,
        isShortened: piece.isShortened && meant.isMove,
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
      _type(piece, meant, isTyped: typed != null, isLate: late != null);
      if (meant.isMove && piece._hasComposition) {
        // The input method typed it again, and that is not told.
        _viewModel.revealAllCursors(kKeyboardSource, horizontally: true);
      }
      if (composing != null) {
        _markComposition(after, composing);
      }
      if (late != null && state != newest) {
        // The system still has to hear of the newest state, and has that then.
        _piece = null;
      }
    } else {
      // The text or the cursor has changed since. What was typed is typed where
      // the cursor is now, but no other place is hit.
      _piece = null;
      _remember((
        text: corrected.oldText.replaceRange(
          corrected.start,
          corrected.end,
          corrected.text,
        ),
        selectionStart: corrected.selectionStart,
        selectionEnd: corrected.selectionEnd,
      ), null);
      if (typed != null) {
        _delegate.type(typed.change.text);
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
  Iterable<_SentState> _sentStatesOf(String text) sync* {
    final now = _now();
    for (final sent in _states.reversed) {
      if (sent.replaceTime case final time? when now - time > _kLongestWay) {
        return;
      }
      if (sent.state.text == text) {
        yield sent;
      }
    }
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
    if (operatingSystem != .linux) {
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
    if (operatingSystem != .linux || start != 0 || end != 0 || length <= 0) {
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
    for (final state in _statesOf(change.oldText)) {
      final isPresent = state == piece?.state;
      if (change.isMove && (!isPresent || piece!.isShortened)) {
        // It may be no more than that. A letter over the same letter is lost when it
        // comes late, but none is typed that nobody has typed.
        break;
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
                start != selectionStart &&
                    (start < selectionStart ||
                        start != end && change.text.isNotEmpty))) {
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

  /// Forgets what the system had before [change], unless it can be for a state
  /// before the last one too. Then the last ones can still be on their way, for what
  /// follows as well.
  void _forgetBefore(TextInputChange change) {
    final now = _now();
    _forget((sent) => now - (sent.replaceTime ?? now) > _kLongestWay);
    bool isPossible(_SentState sent) =>
        sent.state.text == change.oldText && change._isAtCursor(sent.state);
    _isSure =
        _states.length <= 1 ||
        _isSure &&
            isPossible(_states.last) &&
            _states.where(isPossible).length == 1;
    if (_isSure) {
      _forget((_) => true);
    }
  }

  void _forget(bool Function(_SentState sent) test) {
    final forgotten = _states.where(test).toList();
    _states.removeWhere(test);
    final model = _viewModel.model;
    for (final _SentState(:line) in forgotten) {
      if (line != null &&
          !model.isDisposed &&
          !_states.any((sent) => sent.line == line)) {
        model.setTrackedRange(line, null, .neverGrowsWhenTypingAtEdges);
      }
    }
  }

  /// Where [piece] begins now. A program can have changed what is above it.
  Position _startOf(_Piece piece) =>
      Position(_viewModel.selection.startLineNumber, piece.startColumn);

  /// Whether what [sent] has the text of begins at [start] now.
  bool _beginsAt(_SentState sent, Position start) {
    final _SentState(:line, :startColumn) = sent;
    return line != null &&
        startColumn == start.column &&
        _viewModel.model.getTrackedRange(line)?.startLineNumber ==
            start.lineNumber;
  }

  void _remember(TextInputState state, Position? start) {
    final last = _states.lastOrNull;
    final isInPlace = last != null && start != null && _beginsAt(last, start);
    if (isInPlace && last.state == state) {
      return;
    }
    last?.replaceTime = _now();
    if (_states.length == _kMostStates) {
      final first = _states.first;
      _forget((sent) => sent == first);
    }
    if (last != null && last.state.text == state.text) {
      // Only the cursor has moved. A page is not kept once for each step.
      state = (
        text: last.state.text,
        selectionStart: state.selectionStart,
        selectionEnd: state.selectionEnd,
      );
    }
    final model = _viewModel.model;
    _states.add(
      _SentState(
        state,
        line: start == null
            ? null
            : isInPlace
            ? last.line
            // What is typed at the begin of the line stays in it, and a line that is
            // put in front of it does not get into the range.
            : model.setTrackedRange(
                null,
                Range(
                  start.lineNumber,
                  1,
                  start.lineNumber,
                  model.getLineMaxColumn(start.lineNumber),
                ),
                .neverGrowsWhenTypingAtEdges,
              ),
        startColumn: start?.column ?? 0,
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
        replaced: ReplacedText(
          before: before,
          after: after,
          selected: selected,
          // macOS makes a full stop of two spaces. Where the first one is not, the
          // user has typed the second one.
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

  _Piece _cutPiece() {
    final model = _viewModel.model;
    final selection = _viewModel.selection;
    final Selection(
      :startLineNumber,
      :startColumn,
      :endLineNumber,
      :endColumn,
    ) = selection;
    final previous = _piece;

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

    final (selected, :isShortened) = _readSelection(selection);
    return _Piece(
      (
        text: '$before$selected$after',
        selectionStart: before.length,
        selectionEnd: before.length + selected.length,
      ),
      startLineNumber: startLineNumber,
      startColumn: startColumn - before.length,
      endLineNumber: endLineNumber,
      hiddenLength: lengthAfter - after.length,
      isShortened: isShortened,
    );
  }

  /// How many of [length] characters are shown, which were [previous] before.
  static int _choose(int length, int? previous) => switch (previous) {
    _ when length <= _kMost => length,
    final previous? when previous >= _kLeast && previous <= _kMost => previous,
    _ => _kUsual,
  };

  /// The text of [selection], or only its two ends if it is long.
  (String, {bool isShortened}) _readSelection(Selection selection) {
    final model = _viewModel.model;
    if (model.getValueLengthInRange(selection, .lf) <= _kMost) {
      return (model.getValueInRange(selection, .lf), isShortened: false);
    }
    final Position start = selection.startPosition;
    final Position end = selection.endPosition;
    final head = Range.fromPositions(
      start,
      model.modifyPosition(start, _kUsual),
    );
    final tail = Range.fromPositions(model.modifyPosition(end, -_kUsual), end);
    return (
      model.getValueInRange(head, .lf) + model.getValueInRange(tail, .lf),
      isShortened: true,
    );
  }
}
