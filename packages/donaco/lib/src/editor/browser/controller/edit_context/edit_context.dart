import 'dart:math' as math;

import '../../../../base/common/platform.dart';
import '../../../../base/common/strings.dart';
import '../../../common/commands/replace_command.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/ranges/offset_range.dart';
import '../../../common/core/selection.dart';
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

int _elapsedMilliseconds() => _clock.elapsedMilliseconds;
final _clock = Stopwatch()..start();

/// A state that the system has or had.
class _SentState(
  final TextInputState state, {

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
}) {
  /// What the system has now, or null if that is not known.
  _Piece? _piece;

  /// What the system may have, the newest at the end: its changes to a state before
  /// the last one can still be on their way. A change to the last one tells that it
  /// has none before that any more.
  final List<_SentState> _states = [];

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
  bool _isWaiting = false;

  /// Called when nothing is left of what the system knew: it has a new connection
  /// or none.
  void reset() {
    _isWaiting = false;
    _endComposition();
    _piece = null;
    _states.clear();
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
      return;
    }
    final piece = _cutPiece();
    if (piece.state != _piece?.state) {
      _remember(piece.state, gap: piece.gap);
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
    } else if (piece?._hasComposition ?? false) {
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
        ), gap: null);
        _endComposition();
        update();
        return;
      }
      corrected = typed == null ? deletion ?? change : change;
    }
    final meant = typed?.change ?? corrected;
    final isFullStop = _isFullStop(change);
    final isElsewhere =
        leavesComposition ||
        isPresent && piece.isPage && _isElsewhere(piece, meant);
    final page = isElsewhere ? _presentPageOf(piece) : null;
    if (isPresent &&
        isElsewhere == (page != null) &&
        !(piece.isPage && !leavesComposition && _isLate(piece, meant)) &&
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
      _states.clear();
      _remember(state, gap: gap);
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
        _type(piece, isFullStop ? meant._of(end, end, ' ') : meant);
      }
      if (meant.isMove && piece._hasComposition && !leavesComposition) {
        // The input method typed it again, and that is not told.
        _viewModel.revealAllCursors(kKeyboardSource, horizontally: true);
      }
      if (composing != null) {
        _markComposition(after, composing);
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
      ), gap: null);
      if (typed != null) {
        _delegate.type(typed.change.text);
      } else if (isFullStop) {
        _delegate.type(' ');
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
    }
    update();
  }

  void _waitForMore() {
    _isWaiting = true;
    _runLater(() {
      if (_isWaiting && !_viewModel.isDisposed) {
        _isWaiting = false;
        update();
      }
    });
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

  /// Whether macOS has made a full stop of the first of two spaces, as it does
  /// behind a word unless the user has turned that off. In code it is two spaces.
  bool _isFullStop(TextInputChange change) {
    final TextInputChange(:oldText, :start, :end, :text) = change;
    return operatingSystem == .macintosh &&
        // An input method shows it before it types it.
        !_isComposing &&
        text == '. ' &&
        oldText.substring(start, end) == ' ' &&
        change._endsAt(end + 1) &&
        // It is behind the first space that the user has typed the second.
        _statesOf(oldText).any(
          (state) => state.selectionStart == end && state.selectionEnd == end,
        );
  }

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
    for (final _SentState(:state, :gap) in _sentStatesOf(change.oldText)) {
      final isPresent = state == piece?.state;
      if (change.isMove && (!isPresent || gap != null)) {
        // It may be no more than that. A letter over the same letter is lost when it
        // comes late, but none is typed that nobody has typed.
        break;
      }
      if (gap != null && gap < change.start) {
        // Nobody has typed the begin of a long selection and the sign for the rest.
        break;
      }
      final selected = change.oldText.substring(
        state.selectionStart,
        state.selectionEnd,
      );
      if (change.isMove &&
          piece!.isPage &&
          _isLong(selected) &&
          selected.contains('\n')) {
        // A screen reader leaves the selection. Nobody types several lines again, but
        // Enter can come over a line break.
        break;
      }
      if (_restore(change, state) case final change?) {
        return (state: state, change: change);
      }
      if (isPresent &&
          state.selectionStart == state.selectionEnd &&
          change.end == state.selectionStart) {
        // An accent for the letter before the cursor, though that was selected too.
        break;
      }
    }
    return null;
  }

  /// [change] as the system made it if it was typed over what is selected in
  /// [state], otherwise null.
  ///
  /// Flutter leaves out what the typed text and the selection have in common at
  /// the begin. A "to" in the place of a selected "t" is only an "o" behind it, a
  /// "t" in the place of "to" deletes an "o", and a "t" in the place of a "t" only
  /// moves the cursor.
  static TextInputChange? _restore(
    TextInputChange change,
    TextInputState state,
  ) {
    final (text: oldText, :selectionStart, :selectionEnd) = state;
    final TextInputChange(:start, :end) = change;
    if (oldText != change.oldText ||
        !change.isMove && (start < selectionStart || selectionEnd < end)) {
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

  void _remember(TextInputState state, {required int? gap}) {
    _states.lastOrNull?.replaceTime = _now();
    if (_states.length == 8) {
      _states.removeAt(0);
    }
    _states.add(_SentState(state, gap: gap));
  }

  void _type(_Piece piece, TextInputChange change) {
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
    final replacePrevCharCount = math.max(0, selectionStart - start);
    final replaceNextCharCount = math.max(0, end - selectionEnd);
    final positionDelta =
        hasSelection || change.selectionStart != change.selectionEnd
        ? 0
        : change.selectionEnd - (math.min(selectionStart, start) + text.length);
    if (replacePrevCharCount != 0 ||
        replaceNextCharCount != 0 ||
        positionDelta != 0) {
      _delegate.compositionType(
        text,
        replacePrevCharCount: replacePrevCharCount,
        replaceNextCharCount: replaceNextCharCount,
        positionDelta: positionDelta,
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

  /// Whether [change] to the page [piece] was made for a cursor that has gone to
  /// another line since. The text of the page is the same then.
  bool _isLate(_Piece piece, TextInputChange change) {
    final TextInputChange(:oldText, :start, :end, :isMove) = change;
    return !isMove &&
        _leavesLine(piece, change) &&
        !(piece.composing?.containsRange(OffsetRange(start, end)) ?? false) &&
        (!_isElsewhere(piece, change) ||
            _isFullStop(change) ||
            end != piece.selectionEnd &&
                _statesOf(oldText).any((state) => state.selectionEnd == end));
  }

  /// Makes [change] to [page] in the text, for one cursor and as one step for undo.
  void _changeElsewhere(ScreenReaderPage page, TextInputChange change) {
    final model = _viewModel.model;
    final named = change.isMove
        ? page.selectionBetween(change.selectionStart, change.selectionEnd)
        : page.selectionBetween(change.start, change.end);
    // The end of a composition can close a quote, which moves what is behind it.
    final id = model.setTrackedRange(
      null,
      named,
      .neverGrowsWhenTypingAtEdges,
    )!;
    _endComposition();
    if (model.isDisposed) {
      return;
    }
    final target = Selection.fromRange(
      model.getTrackedRange(id)!,
      named.direction,
    );
    model.setTrackedRange(id, null, .neverGrowsWhenTypingAtEdges);
    if (_viewModel.isDisposed) {
      return;
    }
    model.pushStackElement();
    if (change.isMove) {
      _viewModel
        ..setSelections(kKeyboardSource, [target])
        ..revealAllCursors(kKeyboardSource, horizontally: true);
    } else if (!_viewModel.cursorConfig.readOnly) {
      _viewModel.executeCommand(
        ReplaceCommand(target, change.text),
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
