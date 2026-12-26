import 'dart:math' as math;

import '../../../../base/common/platform.dart';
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
}) {
  /// What the system has now, or null if that is not known.
  _Piece? _piece;

  /// What the system may have, the newest at the end: its changes to a state before
  /// the last one can still be on their way. A change to the last one tells that it
  /// has none before that any more.
  final List<TextInputState> _states = [];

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
    if (_isHomeOrEnd(change)) {
      _piece = null;
      update();
      return;
    }
    final corrected = _correct(change);
    final piece = _piece;
    final typed = _findTyped(corrected);
    if (piece != null &&
        change.oldText == piece.state.text &&
        (typed == null || typed.state == piece.state) &&
        _isKnown(piece, typed?.change ?? corrected)) {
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
        isShortened: false,
      );
      _type(piece.state, meant);
    } else {
      // The text or the cursor has changed since. What was typed is typed where
      // the cursor is now, but no other place is hit.
      _piece = null;
      if (typed != null) {
        _delegate.type(typed.change.text);
      } else if (change.oldText != piece?.state.text &&
          corrected.start == corrected.end &&
          corrected.text.isNotEmpty) {
        // The state was one that it had long ago.
        _delegate.type(corrected.text);
      }
    }
    update();
  }

  /// Whether the editor can do [change]: of a long selection the system only has
  /// the ends, so that what it would leave of it is not known here.
  static bool _isKnown(_Piece piece, TextInputChange change) =>
      !piece.isShortened ||
      !change.isMove &&
          change.start <= piece.state.selectionStart &&
          piece.state.selectionEnd <= change.end;

  /// Whether the engine for Linux has moved the cursor itself, for Home or End that
  /// nobody wanted. It tells the whole text as if it were typed. The editor has its
  /// own commands for these keys.
  ///
  /// To type the text of a line at its begin looks the same as End there, and is less
  /// likely.
  static bool _isHomeOrEnd(TextInputChange change) =>
      operatingSystem == .linux &&
      change.text.isNotEmpty &&
      change.text == change.oldText &&
      (change.start == 0 || !change._endsAt(change.start + change.text.length));

  /// [change] as the system has made it.
  ///
  /// On Linux an input method can delete characters around the cursor. The engine
  /// does not name them, and tells the whole new text as if it were typed at the
  /// begin or at the cursor. The cursor is not behind this text then.
  static TextInputChange _correct(TextInputChange change) {
    final TextInputChange(:oldText, :start, :end, :text, :selectionEnd) =
        change;
    if (operatingSystem != .linux ||
        text.isEmpty ||
        text.length >= oldText.length ||
        selectionEnd > text.length ||
        change._endsAt(start + text.length) ||
        !oldText.startsWith(text.substring(0, selectionEnd)) ||
        !oldText.endsWith(text.substring(selectionEnd))) {
      return change;
    }
    return change._of(
      selectionEnd,
      selectionEnd + oldText.length - text.length,
      '',
    );
  }

  /// [change] if it puts a text in the place of the selection, as typing does, and
  /// the state that had this selection: the present one or, when the change comes
  /// late, one before.
  ({TextInputState state, TextInputChange change})? _findTyped(
    TextInputChange change,
  ) {
    for (final state in _states.reversed) {
      if (change.isMove &&
          (state != _piece?.state || (_piece?.isShortened ?? true))) {
        // It may be no more than that. A letter over the same letter is lost when it
        // comes late, but none is typed that nobody has typed.
        break;
      }
      if (_restore(change, state) case final change?) {
        return (state: state, change: change);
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
        start < selectionStart ||
        selectionEnd < end) {
      return null;
    }
    final text =
        oldText.substring(selectionStart, start) +
        change.text +
        oldText.substring(end, selectionEnd);
    return text.isNotEmpty && change._endsAt(selectionStart + text.length)
        ? change._of(selectionStart, selectionEnd, text)
        : null;
  }

  void _remember(TextInputState state) {
    if (_states.length == 8) {
      _states.removeAt(0);
    }
    _states.add(state);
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
      if (selectionStart < start) oldText.substring(selectionStart, start),
      change.text,
      if (end < selectionEnd) oldText.substring(end, selectionEnd),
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
