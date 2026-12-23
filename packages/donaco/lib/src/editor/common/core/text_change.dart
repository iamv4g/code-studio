import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'string_builder.dart';

String _escapeNewLine(String str) =>
    str.replaceAll('\n', r'\n').replaceAll('\r', r'\r');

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

  int get _lengthDelta => newLength - oldLength;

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

  static int _writeStringSize(String str) => 4 + 2 * str.length;

  static int _writeString(ByteData b, String str, int offset) {
    b.setUint32(offset, str.length);
    offset += 4;
    for (var i = 0; i < str.length; i++) {
      b.setUint16(offset, str.codeUnitAt(i), Endian.little);
      offset += 2;
    }
    return offset;
  }

  static String _readString(Uint8List b, int offset) =>
      decodeUtf16Le(b, offset + 4, ByteData.sublistView(b).getUint32(offset));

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
    offset += 8;
    final oldText = _readString(b, offset);
    offset += _writeStringSize(oldText);
    final newText = _readString(b, offset);
    offset += _writeStringSize(newText);
    return (
      change: TextChange(oldPosition, oldText, newPosition, newText),
      end: offset,
    );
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
  return _TextChangeCompressor(prevEdits, currEdits).compress();
}

class _TextChangeCompressor(
  final List<TextChange> _prevEdits,
  final List<TextChange> _currEdits,
) {
  final List<TextChange> _result = [];

  int _prevDeltaOffset = 0;
  int _currDeltaOffset = 0;

  List<TextChange> compress() {
    var prevIndex = 0;
    var currIndex = 0;

    var prevEdit = _prevEdits.elementAtOrNull(prevIndex);
    var currEdit = _currEdits.elementAtOrNull(currIndex);

    while (true) {
      if (prevEdit == null) {
        if (currEdit == null) {
          break;
        }
        _acceptCurr(currEdit);
        currEdit = _currEdits.elementAtOrNull(++currIndex);
        continue;
      }

      if (currEdit == null) {
        _acceptPrev(prevEdit);
        prevEdit = _prevEdits.elementAtOrNull(++prevIndex);
        continue;
      }

      if (currEdit.oldEnd <= prevEdit.newPosition) {
        _acceptCurr(currEdit);
        currEdit = _currEdits.elementAtOrNull(++currIndex);
        continue;
      }

      if (prevEdit.newEnd <= currEdit.oldPosition) {
        _acceptPrev(prevEdit);
        prevEdit = _prevEdits.elementAtOrNull(++prevIndex);
        continue;
      }

      if (currEdit.oldPosition < prevEdit.newPosition) {
        final (e1, e2) = _splitCurr(
          currEdit,
          prevEdit.newPosition - currEdit.oldPosition,
        );
        _acceptCurr(e1);
        currEdit = e2;
        continue;
      }

      if (prevEdit.newPosition < currEdit.oldPosition) {
        final (e1, e2) = _splitPrev(
          prevEdit,
          currEdit.oldPosition - prevEdit.newPosition,
        );
        _acceptPrev(e1);
        prevEdit = e2;
        continue;
      }

      // At this point, currEdit.oldPosition == prevEdit.newPosition

      final TextChange mergePrev;
      final TextChange mergeCurr;

      if (currEdit.oldEnd == prevEdit.newEnd) {
        mergePrev = prevEdit;
        mergeCurr = currEdit;
        prevEdit = _prevEdits.elementAtOrNull(++prevIndex);
        currEdit = _currEdits.elementAtOrNull(++currIndex);
      } else if (currEdit.oldEnd < prevEdit.newEnd) {
        final (e1, e2) = _splitPrev(prevEdit, currEdit.oldLength);
        mergePrev = e1;
        mergeCurr = currEdit;
        prevEdit = e2;
        currEdit = _currEdits.elementAtOrNull(++currIndex);
      } else {
        final (e1, e2) = _splitCurr(currEdit, prevEdit.newLength);
        mergePrev = prevEdit;
        mergeCurr = e1;
        prevEdit = _prevEdits.elementAtOrNull(++prevIndex);
        currEdit = e2;
      }

      _result.add(
        TextChange(
          mergePrev.oldPosition,
          mergePrev.oldText,
          mergeCurr.newPosition,
          mergeCurr.newText,
        ),
      );
      _prevDeltaOffset += mergePrev._lengthDelta;
      _currDeltaOffset += mergeCurr._lengthDelta;
    }

    return [
      for (final edit in _merge(_result))
        // Leave out what changes nothing.
        if (edit.oldText != edit.newText) edit,
    ];
  }

  void _acceptCurr(TextChange currEdit) {
    _result.add(
      TextChange(
        currEdit.oldPosition - _prevDeltaOffset,
        currEdit.oldText,
        currEdit.newPosition,
        currEdit.newText,
      ),
    );
    _currDeltaOffset += currEdit._lengthDelta;
  }

  void _acceptPrev(TextChange prevEdit) {
    _result.add(
      TextChange(
        prevEdit.oldPosition,
        prevEdit.oldText,
        prevEdit.newPosition + _currDeltaOffset,
        prevEdit.newText,
      ),
    );
    _prevDeltaOffset += prevEdit._lengthDelta;
  }

  static (TextChange, TextChange) _splitPrev(TextChange edit, int offset) => (
    TextChange(
      edit.oldPosition,
      edit.oldText,
      edit.newPosition,
      edit.newText.substring(0, offset),
    ),
    TextChange(
      edit.oldEnd,
      '',
      edit.newPosition + offset,
      edit.newText.substring(offset),
    ),
  );

  static (TextChange, TextChange) _splitCurr(TextChange edit, int offset) => (
    TextChange(
      edit.oldPosition,
      edit.oldText.substring(0, offset),
      edit.newPosition,
      edit.newText,
    ),
    TextChange(
      edit.oldPosition + offset,
      edit.oldText.substring(offset),
      edit.newEnd,
      '',
    ),
  );

  /// Joins changes that touch in the old text.
  static List<TextChange> _merge(List<TextChange> edits) {
    final result = <TextChange>[];
    TextChange? first;
    var oldEnd = 0;
    // Each `+` of two strings would copy them on the VM.
    var oldText = StringBuffer();
    var newText = StringBuffer();
    void add() {
      if (first case final first?) {
        result.add(
          TextChange(
            first.oldPosition,
            oldText.toString(),
            first.newPosition,
            newText.toString(),
          ),
        );
      }
    }

    for (final curr in edits) {
      if (first == null || oldEnd != curr.oldPosition) {
        add();
        first = curr;
        oldText = StringBuffer();
        newText = StringBuffer();
      }
      oldText.write(curr.oldText);
      newText.write(curr.newText);
      oldEnd = curr.oldEnd;
    }
    add();

    return result;
  }
}
