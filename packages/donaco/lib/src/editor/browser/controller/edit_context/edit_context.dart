import 'dart:collection';
import 'dart:math' as math;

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
});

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

  /// What the system had before, the newest at the end. Its changes to one of
  /// these can still be on their way.
  final Queue<TextInputState> _previousStates = Queue();

  /// Called when nothing is left of what the system knew: it has a new connection
  /// or none.
  void reset() {
    _piece = null;
    _previousStates.clear();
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
    final typed = _asTyped(change);
    if (piece != null &&
        change.oldText == piece.state.text &&
        (typed == null || typed.state == piece.state) &&
        _isKnown(piece, typed?.change ?? change)) {
      final meant = typed?.change ?? change;
      final TextInputChange(:oldText, :start, :end, :text) = meant;
      final state = (
        text: oldText.replaceRange(start, end, text),
        selectionStart: meant.selectionStart,
        selectionEnd: meant.selectionEnd,
      );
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
      }
    }
    update();
  }

  /// [change] if it puts a text in the place of the selection, as typing does, and
  /// the state that had this selection. That is the present one or, when the
  /// change comes late, one before.
  ({TextInputState state, TextInputChange change})? _asTyped(
    TextInputChange change,
  ) {
    for (final state in _previousStates.toList().reversed) {
      if (state.text != change.oldText) {
        continue;
      }
      if (change.text.isEmpty &&
          change.start == change.end &&
          state != _piece?.state) {
        // The system may only have moved the cursor.
        break;
      }
      final restored = _restore(change, state);
      if (restored.text.isNotEmpty &&
          restored.start == state.selectionStart &&
          restored.end == state.selectionEnd) {
        return (state: state, change: restored);
      }
    }
    // The system types nowhere else. The state was one that it had long ago.
    return change.text.isNotEmpty && change.start == change.end
        ? (
            state: (
              text: change.oldText,
              selectionStart: change.start,
              selectionEnd: change.end,
            ),
            change: change,
          )
        : null;
  }

  /// Whether the editor can do [change]: of a long selection the system only has
  /// the ends, so that what it would leave of it is not known here.
  static bool _isKnown(_Piece piece, TextInputChange change) =>
      !piece.isShortened ||
      change.start <= piece.state.selectionStart &&
          piece.state.selectionEnd <= change.end;

  /// [change] as the system made it to [state].
  ///
  /// Flutter leaves out what begins the text that was typed and was selected
  /// already. A "to" in the place of a selected "t" is only an "o" behind it, and
  /// a "t" only moves the cursor.
  static TextInputChange _restore(
    TextInputChange change,
    TextInputState state,
  ) {
    final (text: _, :selectionStart, :selectionEnd) = state;
    final isShortened =
        selectionStart < selectionEnd &&
        change.start == change.end &&
        (change.text.isNotEmpty
            ? change.start == selectionEnd
            : change.selectionStart == selectionEnd &&
                  change.selectionEnd == selectionEnd);
    return isShortened
        ? TextInputChange(
            oldText: change.oldText,
            start: selectionStart,
            end: selectionEnd,
            text:
                change.oldText.substring(selectionStart, selectionEnd) +
                change.text,
            selectionStart: change.selectionStart,
            selectionEnd: change.selectionEnd,
          )
        : change;
  }

  void _remember(TextInputState state) {
    if (_previousStates.length == 8) {
      _previousStates.removeFirst();
    }
    _previousStates.addLast(state);
  }

  void _type(TextInputState state, TextInputChange change) {
    final (text: _, :selectionStart, :selectionEnd) = state;
    if (change.text.isEmpty && change.start == change.end) {
      if (selectionStart == selectionEnd &&
          change.selectionStart == change.selectionEnd &&
          change.selectionStart != selectionStart) {
        _delegate.compositionType(
          '',
          replacePrevCharCount: 0,
          replaceNextCharCount: 0,
          positionDelta: change.selectionStart - selectionStart,
        );
      }
      return;
    }
    final TextInputChange(:oldText, :start, :end) = change;
    final text = [
      // What stays of the selection, which the editor replaces as a whole
      if (selectionStart < start)
        oldText.substring(selectionStart, math.min(start, selectionEnd)),
      change.text,
      if (end < selectionEnd)
        oldText.substring(math.max(end, selectionStart), selectionEnd),
    ].join();
    final replacePrevCharCount = math.max(0, selectionStart - start);
    final replaceNextCharCount = math.max(0, end - selectionEnd);
    final positionDelta =
        change.selectionStart == change.selectionEnd &&
            selectionStart == selectionEnd
        ? change.selectionStart - (start + change.text.length)
        : 0;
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
