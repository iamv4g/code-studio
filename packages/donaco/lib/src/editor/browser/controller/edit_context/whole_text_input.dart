import 'dart:math' as math;

import '../../../../base/common/strings.dart';
import '../../../common/core/ranges/offset_range.dart';
import 'edit_context.dart';

/// Finds out what a system has changed that tells only its whole text afterwards, as
/// a browser does while Flutter's semantics are on.
///
/// It has to hear of all that such a text field gets and does, in the order in
/// which that happens.
class WholeTextInput {
  TextInputState _state = (text: '', selectionStart: 0, selectionEnd: 0);

  /// Where the text is that an input method composes, once there is one.
  OffsetRange? _composing;

  /// What an input method composes, or null if none does.
  String? _composed;

  /// The system has got [state] from the editor, which ends a composition.
  void replace(TextInputState state) {
    _state = state;
    _composing = null;
    _composed = null;
  }

  /// An input method composes [text] now. The system tells the whole text after that.
  void compose(String text) => _composed = text;

  /// The composition is over, and what is composed stays as it is. Returns null if
  /// there was none in the text.
  TextInputChange? endComposition() {
    final wasComposing = _composing != null;
    _composing = null;
    _composed = null;
    return wasComposing ? _change(_state, 0, 0, '') : null;
  }

  /// What has made [state] of the state before.
  TextInputChange changeTo(TextInputState state) {
    final change = _composed == null
        ? _findChange(state)
        : _findComposition(state, _composed!);
    _state = state;
    return change;
  }

  /// The text before the new cursor is what was typed, also beside the same letters.
  /// It is as short as it can be, so that a change elsewhere names no more than that.
  TextInputChange _findChange(TextInputState state) {
    final (text: oldText, selectionStart: _, selectionEnd: _) = _state;
    final (:text, selectionStart: _, :selectionEnd) = state;
    if (text == oldText) {
      return _change(state, 0, 0, '');
    }
    final suffix = math.min(
      commonSuffixLength(oldText, text),
      text.length - selectionEnd,
    );
    var start = math.min(
      commonPrefixLength(oldText, text),
      math.min(oldText.length, text.length) - suffix,
    );
    if (start > 0 && isHighSurrogate(text.codeUnitAt(start - 1))) {
      start--; // Two characters can have the same first half.
    }
    var end = oldText.length - suffix;
    var newEnd = text.length - suffix;
    while (end > start &&
        newEnd > start &&
        oldText.codeUnitAt(end - 1) == text.codeUnitAt(newEnd - 1)) {
      end--;
      newEnd--;
    }
    if (newEnd < text.length && isLowSurrogate(text.codeUnitAt(newEnd))) {
      end++;
      newEnd++;
    }
    return _change(state, start, end, text.substring(start, newEnd));
  }

  /// [composed] takes the place of what was composed before, or of the selection.
  TextInputChange _findComposition(TextInputState state, String composed) {
    final (text: oldText, :selectionStart, :selectionEnd) = _state;
    final OffsetRange(:start, :endExclusive) =
        _composing ?? OffsetRange(selectionStart, selectionEnd);
    final text = state.text;
    if (text == oldText.replaceRange(start, endExclusive, composed)) {
      _composing = .ofStartAndLength(start, composed.length);
      return text == oldText
          ? _change(state, 0, 0, '')
          : _change(state, start, endExclusive, composed);
    }
    // An input method can also begin with a text that is there already.
    final change = _findChange(state);
    final least = change.start + change.text.length - composed.length;
    for (var i = math.max(least, 0); i <= change.start; i++) {
      if (text.startsWith(composed, i)) {
        _composing = .ofStartAndLength(i, composed.length);
        return _change(
          state,
          i,
          i + composed.length + oldText.length - text.length,
          composed,
        );
      }
    }
    return change;
  }

  TextInputChange _change(
    TextInputState state,
    int start,
    int end,
    String text,
  ) => TextInputChange(
    oldText: _state.text,
    start: start,
    end: end,
    text: text,
    selectionStart: state.selectionStart,
    selectionEnd: state.selectionEnd,
    composing: _composing,
  );
}
