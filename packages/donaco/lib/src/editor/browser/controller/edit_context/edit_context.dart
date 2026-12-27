import 'dart:math' as math;

import '../../../../base/common/platform.dart';
import '../../../../base/common/strings.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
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
}) {
  /// The same new text and selection from another change.
  TextInputChange _of(int start, int end, String text) => TextInputChange(
    oldText: oldText,
    start: start,
    end: end,
    text: text,
    selectionStart: selectionStart,
    selectionEnd: selectionEnd,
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

/// How long a change to a state can be on its way after the system got another one,
/// in milliseconds.
const _kLongestWay = 1000;

int _elapsedMilliseconds() => _clock.elapsedMilliseconds;
final _clock = Stopwatch()..start();

/// A state that the system has or had.
class _SentState(final TextInputState state) {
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
});

/// Tells the system the text around the cursor, and turns what the system does to
/// it into typing. It has no connection to the system itself.
class EditContext(
  final ViewModel _viewModel,
  final ICommandDelegate _delegate, {

  /// Gives the system a new state in place of the one that it has.
  required final void Function(TextInputState state) _send,

  /// The time in milliseconds, from any start.
  final int Function() _now = _elapsedMilliseconds,
}) {
  /// What the system has now, or null if that is not known.
  _Piece? _piece;

  /// What the system may have, the newest at the end: its changes to a state before
  /// the last one can still be on their way. A change to the last one tells that it
  /// has none before that any more.
  final List<_SentState> _states = [];

  /// Called when nothing is left of what the system knew: it has a new connection
  /// or none.
  void reset() {
    _piece = null;
    _states.clear();
  }

  /// Gives the system the text and the selection, unless it has them already.
  void update() {
    final piece = _cutPiece();
    if (piece.state != _piece?.state) {
      _remember(piece.state);
      _send(piece.state);
    }
    _piece = piece;
  }

  /// Does what the system did. Afterwards the system has what became of it, which
  /// can be something else: a second bracket, or nothing in a read-only editor.
  void apply(TextInputChange change) {
    final piece = _piece;
    if (_isHomeOrEnd(change)) {
      _piece = null;
      update();
      return;
    }
    final deletion = _findDeletion(change);
    // A single character can also be typed late where the cursor was before.
    final typed = deletion != null && _isLong(change.text)
        ? null
        : _findTyped(change);
    final corrected = typed == null ? deletion ?? change : change;
    final isFullStop = _isFullStop(change);
    if (piece != null &&
        change.oldText == piece.state.text &&
        (typed == null || typed.state == piece.state) &&
        // Of a long selection the system only has the ends: what another change would
        // leave of it is not known here.
        (!piece.isShortened || typed != null)) {
      final meant = typed?.change ?? corrected;
      final TextInputChange(:oldText, :start, :end, :text) = meant;
      final state = (
        text: oldText.replaceRange(start, end, text),
        selectionStart: meant.selectionStart,
        selectionEnd: meant.selectionEnd,
      );
      _states.clear();
      _remember(state);
      _piece = _Piece(
        state,
        startLineNumber: piece.startLineNumber,
        startColumn: piece.startColumn,
        endLineNumber: piece.endLineNumber,
        hiddenLength: piece.hiddenLength,
        isShortened: piece.isShortened,
      );
      _type(piece.state, isFullStop ? meant._of(end, end, ' ') : meant);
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
      ));
      if (typed != null) {
        _delegate.type(typed.change.text);
      } else if (isFullStop) {
        _delegate.type(' ');
      } else if (change.oldText != piece?.state.text &&
          corrected.start == corrected.end &&
          corrected.text.isNotEmpty) {
        // The state was one that it had long ago.
        _delegate.type(corrected.text);
      }
    }
    update();
  }

  /// The states with [text] to which a change can have been made, the newest first.
  Iterable<TextInputState> _statesOf(String text) sync* {
    final now = _now();
    for (final _SentState(:state, :replaceTime) in _states.reversed) {
      if (replaceTime != null && now - replaceTime > _kLongestWay) {
        return;
      }
      if (state.text == text) {
        yield state;
      }
    }
  }

  /// Whether macOS has made a full stop of the first of two spaces, as it does
  /// behind a word unless the user has turned that off. In code it is two spaces.
  bool _isFullStop(TextInputChange change) {
    final TextInputChange(:oldText, :start, :end, :text) = change;
    return operatingSystem == .macintosh &&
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
    for (final state in _statesOf(change.oldText)) {
      final isPresent = state == piece?.state;
      if (change.isMove && (!isPresent || piece!.isShortened)) {
        // It may be no more than that. A letter over the same letter is lost when it
        // comes late, but none is typed that nobody has typed.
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

  void _remember(TextInputState state) {
    _states.lastOrNull?.replaceTime = _now();
    if (_states.length == 8) {
      _states.removeAt(0);
    }
    _states.add(_SentState(state));
  }

  void _type(TextInputState state, TextInputChange change) {
    final (text: _, :selectionStart, :selectionEnd) = state;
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
