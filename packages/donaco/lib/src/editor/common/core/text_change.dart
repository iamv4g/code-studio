import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../../../base/common/strings.dart' as strings;
import 'string_builder.dart';

String _escapeNewLine(String str) =>
    str.replaceAll('\n', r'\n').replaceAll('\r', r'\r');

/// From this length on a text of basic ASCII takes one byte for a character, and
/// not two as in upstream. One edit of many lines keeps all text between them.
const _kPackedLength = 256;

/// Is set in the length of a text with one byte for a character.
const _kPacked = 0x80000000;

/// A replacement of one text by another, with its position before and after a
/// set of changes.
@immutable
class const TextChange(
  final int oldPosition,
  final String oldText,
  final int newPosition,
  final String newText,
) {
  int get oldLength => oldText.length;

  int get oldEnd => oldPosition + oldText.length;

  int get newLength => newText.length;

  int get newEnd => newPosition + newText.length;

  @override
  bool operator ==(Object other) =>
      other is TextChange &&
      oldPosition == other.oldPosition &&
      oldText == other.oldText &&
      newPosition == other.newPosition &&
      newText == other.newText;

  @override
  int get hashCode => Object.hash(oldPosition, oldText, newPosition, newText);

  @override
  String toString() {
    if (oldText.isEmpty) {
      return '(insert@$oldPosition "${_escapeNewLine(newText)}")';
    }
    if (newText.isEmpty) {
      return '(delete@$oldPosition "${_escapeNewLine(oldText)}")';
    }
    return '(replace@$oldPosition "${_escapeNewLine(oldText)}" '
        'with "${_escapeNewLine(newText)}")';
  }

  static int _writeStringSize(String str) =>
      str.length >= _kPackedLength && strings.isBasicAscii(str)
      ? 4 + str.length
      : 4 + 2 * str.length;

  static int _writeString(ByteData b, String str, int offset) {
    // Not asked before, which would go through a long text once more.
    if (str.length >= _kPackedLength &&
        Uint8List.sublistView(b, offset + 4).trySetBasicAscii(str)) {
      b.setUint32(offset, _kPacked + str.length);
      return offset + 4 + str.length;
    }
    b.setUint32(offset, str.length);
    offset += 4;
    for (var i = 0; i < str.length; i++) {
      b.setUint16(offset, str.codeUnitAt(i), Endian.little);
      offset += 2;
    }
    return offset;
  }

  static (String, int end) _readString(ByteData b, int offset) {
    final length = b.getUint32(offset);
    offset += 4;
    if (length < _kPacked) {
      return (decodeUtf16Le(b, offset, length), offset + 2 * length);
    }
    final end = offset + length - _kPacked;
    // On the web the decoder of the browser does this.
    return (utf8.decode(Uint8List.sublistView(b, offset, end)), end);
  }

  /// The number of bytes that [write] needs.
  int get writeSize =>
      4 // oldPosition
      +
      4 // newPosition
      +
      _writeStringSize(oldText) +
      _writeStringSize(newText);

  /// Writes this change to [b] at [offset], and returns the offset after it.
  int write(Uint8List b, int offset) {
    final data = ByteData.sublistView(b)
      ..setUint32(offset, oldPosition)
      ..setUint32(offset + 4, newPosition);
    offset = _writeString(data, oldText, offset + 8);
    return _writeString(data, newText, offset);
  }

  /// Reads a change from [b] at [offset]. The end is the offset after it.
  static ({TextChange change, int end}) read(Uint8List b, int offset) {
    final data = ByteData.sublistView(b);
    final oldPosition = data.getUint32(offset);
    final newPosition = data.getUint32(offset + 4);
    final (oldText, oldEnd) = _readString(data, offset + 8);
    final (newText, end) = _readString(data, oldEnd);
    return (
      change: TextChange(oldPosition, oldText, newPosition, newText),
      end: end,
    );
  }
}

extension on Uint8List {
  /// Writes [text] to the start if it is one of [strings.isBasicAscii], and
  /// returns whether it is. Otherwise this has a part of it.
  bool trySetBasicAscii(String text) {
    for (var i = 0; i < text.length; i++) {
      final unit = text.codeUnitAt(i);
      if (unit < 0x20 && unit != 0x0a && unit != 0x09 && unit != 0x0d ||
          unit > 0x7e) {
        return false;
      }
      this[i] = unit;
    }
    return true;
  }
}

/// Joins two sets of changes that were made one after the other into one with
/// the same effect.
List<TextChange> compressConsecutiveTextChanges(
  List<TextChange>? prevEdits,
  List<TextChange> currEdits,
) {
  if (prevEdits == null || prevEdits.isEmpty) {
    return currEdits;
  }
  return _TextChangeCompressor(
    _Cursor(prevEdits),
    _Cursor(currEdits),
  ).compress();
}

/// The changes that are still to be joined with others.
///
/// A change is only split from its start. So it stays as it is, and the cursor
/// knows how much of its two texts was taken. Upstream copies the rest each
/// time, which V8 does without copying the text.
class _Cursor(final List<TextChange> _edits) {
  final int _length = _edits.length;
  int _index = 0;

  /// The change at [_index]. To ask the list for it each time takes longer.
  late TextChange _edit = _edits.first;

  /// What was taken of the texts of [_edit].
  int _oldStart = 0;
  int _newStart = 0;

  bool get isDone => _index == _length;

  int get oldPosition => _edit.oldPosition + _oldStart;

  int get newPosition => _edit.newPosition + _newStart;

  int get oldLength => _edit.oldLength - _oldStart;

  int get newLength => _edit.newLength - _newStart;

  int get oldEnd => _edit.oldEnd;

  int get newEnd => _edit.newEnd;

  /// Takes [length] characters of the old text.
  String takeOld(int length) =>
      _part(_edit.oldText, _oldStart, _oldStart += length);

  /// Takes [length] characters of the new text.
  String takeNew(int length) =>
      _part(_edit.newText, _newStart, _newStart += length);

  /// As `substring`, which is slow to see that all of the text is asked for.
  static String _part(String text, int start, int end) =>
      start == 0 && end == text.length ? text : text.substring(start, end);

  /// Goes to the next change if nothing is left of this one.
  void advance() {
    if (_oldStart == _edit.oldLength && _newStart == _edit.newLength) {
      _index++;
      _oldStart = 0;
      _newStart = 0;
      if (!isDone) {
        _edit = _edits[_index];
      }
    }
  }
}

/// A text that is made of parts.
///
/// Most have one or two. Then a [StringBuffer] would cost more than the rest of
/// the work. With more of them each `+` of two strings would copy all that came
/// before on the VM.
class _JoinedText {
  String _first = '';
  String _second = '';
  StringBuffer? _all;

  void add(String part) {
    if (part.isEmpty) {
      return;
    }
    if (_all case final all?) {
      all.write(part);
    } else if (_first.isEmpty) {
      _first = part;
    } else if (_second.isEmpty) {
      _second = part;
    } else {
      _all = StringBuffer(_first)
        ..write(_second)
        ..write(part);
    }
  }

  /// Returns the text and starts a new one.
  String take() {
    final text =
        _all?.toString() ?? (_second.isEmpty ? _first : _first + _second);
    _first = _second = '';
    _all = null;
    return text;
  }
}

/// Joins two sets of changes that follow each other, in one pass.
///
/// To compare it with `TextChangeCompressor` of upstream:
///
/// - [_prev] and [_curr] are `prevEdit` with `prevIndex` and `currEdit` with
///   `currIndex`. Where upstream splits a change into `e1`, which it accepts,
///   and `e2`, which stays, a cursor takes the length of `e1` and moves on. So
///   its positions and lengths are always those of `e2`.
/// - [compress] has the cases of upstream in their order: no `prevEdit`, no
///   `currEdit`, `currEdit` before `prevEdit`, `prevEdit` before `currEdit`,
///   `_splitCurr`, `_splitPrev`, and both at one place. The last has three
///   branches upstream, for equal ends and for each end that comes first. Here
///   [_acceptBoth] takes the shorter length, and [_Cursor.advance] goes on
///   where nothing is left.
/// - [_acceptCurr] and [_acceptPrev] have `_rebaseCurr` and `_rebasePrev` in
///   them.
/// - [_startChange] is `_merge` and [_finishChange] is `_removeNoOps`, done with
///   each part and not with a list of all parts at the end.
class _TextChangeCompressor(final _Cursor _prev, final _Cursor _curr) {
  final List<TextChange> _result = [];

  int _prevDeltaOffset = 0;
  int _currDeltaOffset = 0;

  /// The change to which the next one is added if they touch in the old text.
  final _oldText = _JoinedText();
  final _newText = _JoinedText();
  int _oldPosition = 0;
  int _newPosition = 0;

  /// Its end in the old text, or -1 if there is none.
  int _oldEnd = -1;

  List<TextChange> compress() {
    final prev = _prev;
    final curr = _curr;
    while (true) {
      if (prev.isDone) {
        if (curr.isDone) {
          break;
        }
        _acceptCurr(curr.oldLength);
      } else if (curr.isDone) {
        _acceptPrev(prev.newLength);
      } else if (curr.oldEnd <= prev.newPosition) {
        _acceptCurr(curr.oldLength);
      } else if (prev.newEnd <= curr.oldPosition) {
        _acceptPrev(prev.newLength);
      } else if (curr.oldPosition < prev.newPosition) {
        _acceptCurr(prev.newPosition - curr.oldPosition);
      } else if (prev.newPosition < curr.oldPosition) {
        _acceptPrev(curr.oldPosition - prev.newPosition);
      } else {
        _acceptBoth(math.min(curr.oldLength, prev.newLength));
      }
    }
    _finishChange();
    return _result;
  }

  /// Takes a change of the second set with [length] characters of its old text.
  void _acceptCurr(int length) {
    final curr = _curr;
    final newLength = curr.newLength;
    _startChange(curr.oldPosition - _prevDeltaOffset, length, curr.newPosition);
    _oldText.add(curr.takeOld(length));
    _newText.add(curr.takeNew(newLength));
    _currDeltaOffset += newLength - length;
    curr.advance();
  }

  /// Takes a change of the first set with [length] characters of its new text.
  void _acceptPrev(int length) {
    final prev = _prev;
    final oldLength = prev.oldLength;
    _startChange(
      prev.oldPosition,
      oldLength,
      prev.newPosition + _currDeltaOffset,
    );
    _oldText.add(prev.takeOld(oldLength));
    _newText.add(prev.takeNew(length));
    _prevDeltaOffset += length - oldLength;
    prev.advance();
  }

  /// Takes [length] characters that the first set put in and the second one
  /// replaces.
  void _acceptBoth(int length) {
    final prev = _prev;
    final curr = _curr;
    final oldLength = prev.oldLength;
    final newLength = curr.newLength;
    _startChange(prev.oldPosition, oldLength, curr.newPosition);
    _oldText.add(prev.takeOld(oldLength));
    _newText.add(curr.takeNew(newLength));
    prev._newStart += length;
    curr._oldStart += length;
    _prevDeltaOffset += length - oldLength;
    _currDeltaOffset += newLength - length;
    prev.advance();
    curr.advance();
  }

  /// Starts a new change, unless this one touches the last one in the old text.
  void _startChange(int oldPosition, int oldLength, int newPosition) {
    if (_oldEnd != oldPosition) {
      _finishChange();
      _oldPosition = oldPosition;
      _newPosition = newPosition;
    }
    _oldEnd = oldPosition + oldLength;
  }

  void _finishChange() {
    final oldText = _oldText.take();
    final newText = _newText.take();
    // Leave out what changes nothing.
    if (oldText != newText) {
      _result.add(TextChange(_oldPosition, oldText, _newPosition, newText));
    }
  }
}
