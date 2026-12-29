import 'dart:math' as math;

import '../../../../base/common/strings.dart';
import '../../../common/core/ranges/offset_range.dart';
import 'edit_context.dart';

/// Finds out what a browser has changed, of which it tells only the whole text
/// afterwards.
///
/// It has to hear of all that such a text field gets and does, in the order in
/// which that happens.
class WholeTextInput {
  TextInputState _state = (text: '', selectionStart: 0, selectionEnd: 0);

  /// Where the text is that an input method composes, once there is one.
  OffsetRange? _composing;

  /// What an input method composes from the next change on, or null if it has not
  /// said that.
  String? _composed;

  /// Whether the next change is more than a move of the cursor.
  bool _isInput = false;

  /// The system has got [state] from the editor, which ends a composition.
  void replace(TextInputState state) {
    _state = state;
    _composing = null;
    _composed = null;
    _isInput = false;
  }

  /// The system changes the text now, be it to the same one. It tells the whole
  /// text after that.
  void startInput() => _isInput = true;

  /// An input method composes [text] now. The system tells the whole text after
  /// that, if it is another one.
  void compose(String text) =>
      _composed = text == _composing?.substring(_state.text) ? null : text;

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
    final change = _composed == null && _composing == null
        ? _findTyping(state)
        : _findComposition(state);
    _state = state;
    _composed = null;
    _isInput = false;
    return change;
  }

  /// What takes the place of [place] when that makes [text], or null if something
  /// else has changed.
  String? _findReplacement(OffsetRange place, String text) {
    final oldText = _state.text;
    final end = text.length - (oldText.length - place.endExclusive);
    return end >= place.start &&
            text.startsWith(oldText.substring(0, place.start)) &&
            text.endsWith(oldText.substring(place.endExclusive))
        ? text.substring(place.start, end)
        : null;
  }

  /// A text that is typed takes the place of all that was selected, also where a part
  /// of it is the same: at the other cursors it can be another one.
  TextInputChange _findTyping(TextInputState state) {
    final (text: oldText, selectionStart: start, selectionEnd: end) = _state;
    final (:text, :selectionStart, :selectionEnd) = state;
    if (selectionStart == selectionEnd && (_isInput || text != oldText)) {
      final typed = _findReplacement(OffsetRange(start, end), text);
      if (typed != null && selectionEnd == start + typed.length) {
        return _change(state, start, end, typed);
      }
    }
    return _findChange(state);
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

  /// What is composed takes the place of what was composed before, or of the
  /// selection. An input method does not say each time what it is: Safari takes the
  /// text out and puts another one in at the end.
  TextInputChange _findComposition(TextInputState state) {
    final (text: oldText, :selectionStart, :selectionEnd) = _state;
    final text = state.text;
    final place = _composing ?? OffsetRange(selectionStart, selectionEnd);
    final replacement = _findReplacement(place, text);
    final composed = _composed ?? replacement;
    if (composed != null && composed != replacement) {
      // An input method can also begin with a text that is there already. If it
      // changes nothing, that is the text at the cursor.
      final change = _findChange(state);
      final start = change.isMove ? state.selectionEnd : change.start;
      final least = start + change.text.length - composed.length;
      for (var i = math.max(least, 0); i <= start; i++) {
        if (text.startsWith(composed, i)) {
          _composing = .ofStartAndLength(i, composed.length);
          // What is only taken up is not typed, so that redo stays.
          return change.isMove
              ? _change(state, 0, 0, '')
              : _change(
                  state,
                  i,
                  i + composed.length + oldText.length - text.length,
                  composed,
                );
        }
      }
    }
    if (replacement == null || _composing == null && composed != replacement) {
      _composing = null;
      return _findChange(state);
    }
    _composing = .ofStartAndLength(place.start, replacement.length);
    return text == oldText
        ? _change(state, 0, 0, '')
        : _change(state, place.start, place.endExclusive, replacement);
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
