import 'dart:math' as math;
import 'dart:typed_data';

import '../core/misc/eol_counter.dart';
import '../core/position.dart';
import '../core/range.dart';
import '../core/ranges/line_range.dart';
import 'contiguous_tokens_editing.dart';

/// Represents contiguous tokens over a contiguous range of lines.
class ContiguousMultilineTokens(
  var int _startLineNumber,
  List<Uint32List> tokens,
) {
  /// Reads what [serialize] has written to [buff] at [offset], and returns it
  /// with the offset after it.
  ///
  /// The tokens stay in [buff], so that edits change it.
  static ({ContiguousMultilineTokens tokens, int end}) deserialize(
    Uint8List buff,
    int offset,
  ) {
    final data = ByteData.sublistView(buff);
    final startLineNumber = data.getUint32(offset);
    final count = data.getUint32(offset + 4);
    offset += 8;
    final tokens = <Uint32List>[];
    for (var i = 0; i < count; i++) {
      final byteCount = data.getUint32(offset);
      offset += 4;
      tokens.add(Uint32List.sublistView(buff, offset, offset + byteCount));
      offset += byteCount;
    }
    return (
      tokens: ContiguousMultilineTokens(startLineNumber, tokens),
      end: offset,
    );
  }

  /// The tokens are stored in a binary format. There is an element for each
  /// line, so `tokens[index]` contains all tokens on line
  /// `startLineNumber + index`.
  ///
  /// On a specific line, each token occupies two array indices. For token i:
  ///  - at offset 2*i => endOffset
  ///  - at offset 2*i + 1 => metadata
  List<Uint32List?> _tokens = [...tokens];

  /// (Inclusive) start line number for these tokens.
  int get startLineNumber => _startLineNumber;

  /// (Inclusive) end line number for these tokens.
  int get endLineNumber => _startLineNumber + _tokens.length - 1;

  LineRange get lineRange =>
      LineRange(_startLineNumber, _startLineNumber + _tokens.length);

  /// Returns the end offset and the metadata of each token in turn, or null if
  /// the tokens of the line are not known.
  Uint32List? getLineTokens(int lineNumber) =>
      _tokens[lineNumber - _startLineNumber];

  void appendLineTokens(Uint32List lineTokens) => _tokens.add(lineTokens);

  /// The number of bytes that [serialize] needs.
  int get serializeSize {
    var result = 0;
    result += 4; // 4 bytes for the start line number
    result += 4; // 4 bytes for the line count
    for (final lineTokens in _tokens) {
      result += 4; // 4 bytes for the byte count
      result += _knownTokens(lineTokens).lengthInBytes;
    }
    return result;
  }

  /// Writes these tokens to [destination] at [offset], and returns the offset
  /// after them.
  int serialize(Uint8List destination, int offset) {
    final data = ByteData.sublistView(destination)
      ..setUint32(offset, _startLineNumber)
      ..setUint32(offset + 4, _tokens.length);
    offset += 8;
    for (final lineTokens in _tokens) {
      final bytes = Uint8List.sublistView(_knownTokens(lineTokens));
      data.setUint32(offset, bytes.length);
      offset += 4;
      destination.setAll(offset, bytes);
      offset += bytes.length;
    }
    return offset;
  }

  static Uint32List _knownTokens(Uint32List? lineTokens) =>
      lineTokens ?? (throw UnsupportedError('Not supported!'));

  void applyEdit(Range range, String text) {
    final (:eolCount, :firstLineLength, lastLineLength: _, eol: _) = countEol(
      text,
    );
    _acceptDeleteRange(range);
    _acceptInsertText(range.startPosition, eolCount, firstLineLength);
  }

  void _acceptDeleteRange(Range range) {
    if (range.isEmpty) {
      // Nothing to delete
      return;
    }

    final firstLineIndex = range.startLineNumber - _startLineNumber;
    final lastLineIndex = range.endLineNumber - _startLineNumber;

    if (lastLineIndex < 0) {
      // this deletion occurs entirely before this block, so we only need to
      // adjust line numbers
      final deletedLinesCount = lastLineIndex - firstLineIndex;
      _startLineNumber -= deletedLinesCount;
      return;
    }

    if (firstLineIndex >= _tokens.length) {
      // this deletion occurs entirely after this block, so there is nothing to
      // do
      return;
    }

    if (firstLineIndex < 0 && lastLineIndex >= _tokens.length) {
      // this deletion completely encompasses this block
      _startLineNumber = 0;
      _tokens = [];
      return;
    }

    if (firstLineIndex == lastLineIndex) {
      // a delete on a single line
      _tokens[firstLineIndex] = deleteLineTokens(
        _tokens[firstLineIndex],
        range.startColumn - 1,
        range.endColumn - 1,
      );
      return;
    }

    if (firstLineIndex >= 0) {
      // The first line survives
      final firstLineTokens = deleteLineTokensEnding(
        _tokens[firstLineIndex],
        range.startColumn - 1,
      );

      // Null if the last line does not survive
      final lastLineTokens = lastLineIndex < _tokens.length
          ? deleteLineTokensBeginning(
              _tokens[lastLineIndex],
              range.endColumn - 1,
            )
          : null;

      // Take remaining text on last line and append it to remaining text on
      // first line
      _tokens[firstLineIndex] = joinLineTokens(firstLineTokens, lastLineTokens);

      // Delete the other lines
      _tokens.removeRange(
        firstLineIndex + 1,
        math.min(lastLineIndex + 1, _tokens.length),
      );
    } else {
      // The first line does not survive

      final deletedBefore = -firstLineIndex;
      _startLineNumber -= deletedBefore;

      // Remove beginning from last line
      _tokens[lastLineIndex] = deleteLineTokensBeginning(
        _tokens[lastLineIndex],
        range.endColumn - 1,
      );

      // Delete lines
      _tokens.removeRange(0, lastLineIndex);
    }
  }

  void _acceptInsertText(Position position, int eolCount, int firstLineLength) {
    if (eolCount == 0 && firstLineLength == 0) {
      // Nothing to insert
      return;
    }

    final lineIndex = position.lineNumber - _startLineNumber;

    if (lineIndex < 0) {
      // this insertion occurs before this block, so we only need to adjust line
      // numbers
      _startLineNumber += eolCount;
      return;
    }

    if (lineIndex >= _tokens.length) {
      // this insertion occurs after this block, so there is nothing to do
      return;
    }

    if (eolCount != 0) {
      _tokens[lineIndex] = deleteLineTokensEnding(
        _tokens[lineIndex],
        position.column - 1,
      );
    }
    _tokens[lineIndex] = insertIntoLineTokens(
      _tokens[lineIndex],
      position.column - 1,
      firstLineLength,
    );

    _insertLines(position.lineNumber, eolCount);
  }

  void _insertLines(int insertIndex, int insertCount) => _tokens.insertAll(
    math.min(insertIndex, _tokens.length),
    List.filled(insertCount, null),
  );
}
