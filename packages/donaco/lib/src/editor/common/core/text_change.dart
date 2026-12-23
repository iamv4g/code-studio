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
  return _TextChangeCompressor(
    [for (final edit in prevEdits) _Change.of(edit)],
    [for (final edit in currEdits) _Change.of(edit)],
  ).compress();
}

/// A part of a text. To split it copies nothing: a change that is split many
/// times would otherwise be copied each time.
class const _Slice(final String source, final int start, final int end) {
  new of(String source) : this(source, 0, source.length);

  static const empty = _Slice('', 0, 0);

  int get length => end - start;

  (_Slice, _Slice) split(int offset) => (
    _Slice(source, start, start + offset),
    _Slice(source, start + offset, end),
  );

  @override
  String toString() => source.substring(start, end);
}

/// A [TextChange] whose texts are parts of others.
class const _Change(
  final int oldPosition,
  final _Slice oldText,
  final int newPosition,
  final _Slice newText,
) {
  new of(TextChange change)
    : this(
        change.oldPosition,
        _Slice.of(change.oldText),
        change.newPosition,
        _Slice.of(change.newText),
      );

  int get oldEnd => oldPosition + oldText.length;

  int get newEnd => newPosition + newText.length;

  int get lengthDelta => newText.length - oldText.length;

  /// Splits the new text at [offset].
  (_Change, _Change) splitNew(int offset) {
    final (preText, postText) = newText.split(offset);
    return (
      _Change(oldPosition, oldText, newPosition, preText),
      _Change(oldEnd, _Slice.empty, newPosition + offset, postText),
    );
  }

  /// Splits the old text at [offset].
  (_Change, _Change) splitOld(int offset) {
    final (preText, postText) = oldText.split(offset);
    return (
      _Change(oldPosition, preText, newPosition, newText),
      _Change(oldPosition + offset, postText, newEnd, _Slice.empty),
    );
  }
}

class _TextChangeCompressor(
  final List<_Change> _prevEdits,
  final List<_Change> _currEdits,
) {
  final List<_Change> _result = [];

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
        final (e1, e2) = currEdit.splitOld(
          prevEdit.newPosition - currEdit.oldPosition,
        );
        _acceptCurr(e1);
        currEdit = e2;
        continue;
      }

      if (prevEdit.newPosition < currEdit.oldPosition) {
        final (e1, e2) = prevEdit.splitNew(
          currEdit.oldPosition - prevEdit.newPosition,
        );
        _acceptPrev(e1);
        prevEdit = e2;
        continue;
      }

      // At this point, currEdit.oldPosition == prevEdit.newPosition

      final _Change mergePrev;
      final _Change mergeCurr;

      if (currEdit.oldEnd == prevEdit.newEnd) {
        mergePrev = prevEdit;
        mergeCurr = currEdit;
        prevEdit = _prevEdits.elementAtOrNull(++prevIndex);
        currEdit = _currEdits.elementAtOrNull(++currIndex);
      } else if (currEdit.oldEnd < prevEdit.newEnd) {
        final (e1, e2) = prevEdit.splitNew(currEdit.oldText.length);
        mergePrev = e1;
        mergeCurr = currEdit;
        prevEdit = e2;
        currEdit = _currEdits.elementAtOrNull(++currIndex);
      } else {
        final (e1, e2) = currEdit.splitOld(prevEdit.newText.length);
        mergePrev = prevEdit;
        mergeCurr = e1;
        prevEdit = _prevEdits.elementAtOrNull(++prevIndex);
        currEdit = e2;
      }

      _result.add(
        _Change(
          mergePrev.oldPosition,
          mergePrev.oldText,
          mergeCurr.newPosition,
          mergeCurr.newText,
        ),
      );
      _prevDeltaOffset += mergePrev.lengthDelta;
      _currDeltaOffset += mergeCurr.lengthDelta;
    }

    return [
      for (final edit in _merge(_result))
        // Leave out what changes nothing.
        if (edit.oldText != edit.newText) edit,
    ];
  }

  void _acceptCurr(_Change currEdit) {
    _result.add(
      _Change(
        currEdit.oldPosition - _prevDeltaOffset,
        currEdit.oldText,
        currEdit.newPosition,
        currEdit.newText,
      ),
    );
    _currDeltaOffset += currEdit.lengthDelta;
  }

  void _acceptPrev(_Change prevEdit) {
    _result.add(
      _Change(
        prevEdit.oldPosition,
        prevEdit.oldText,
        prevEdit.newPosition + _currDeltaOffset,
        prevEdit.newText,
      ),
    );
    _prevDeltaOffset += prevEdit.lengthDelta;
  }

  /// Joins changes that touch in the old text.
  static List<TextChange> _merge(List<_Change> edits) {
    final result = <TextChange>[];
    _Change? first;
    late int oldEnd;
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
