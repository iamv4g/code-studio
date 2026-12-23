import 'dart:math' as math;
import 'dart:typed_data';

import '../core/range.dart';
import '../encoded_token_attributes.dart';
import '../languages.dart';
import '../model.dart';
import 'line_tokens.dart';
import 'sparse_multiline_tokens.dart';

/// Represents sparse tokens in a text model.
class SparseTokensStore(final ILanguageIdCodec _languageIdCodec) {
  List<SparseMultilineTokens> _pieces = [];
  bool _isComplete = false;

  void flush() {
    _pieces = [];
    _isComplete = false;
  }

  bool get isEmpty => _pieces.isEmpty;

  /// Whether the tokens are those of the whole text.
  bool get isComplete => _isComplete;

  /// Replaces all tokens by those of [pieces], and reports the ones that are
  /// not in the text of [textModel].
  void set(
    List<SparseMultilineTokens>? pieces, {
    required bool isComplete,
    ITextModel? textModel,
  }) {
    _pieces = [...?pieces];
    _isComplete = isComplete;

    if (textModel != null) {
      for (final piece in _pieces) {
        piece.reportIfInvalid(textModel);
      }
    }
  }

  /// Replaces the tokens in [range] by those of [pieces], and returns the range
  /// where tokens may have changed.
  Range setPartial(Range range, List<SparseMultilineTokens> pieces) {
    if (pieces.isNotEmpty) {
      final firstRange = pieces.first.range;
      final lastRange = pieces.last.range;
      if (firstRange == null || lastRange == null) {
        return range;
      }
      range = range.plusRange(firstRange).plusRange(lastRange);
    }

    int? insertPosition;
    for (var i = 0; i < _pieces.length; i++) {
      final piece = _pieces[i];
      if (piece.endLineNumber < range.startLineNumber) {
        // this piece is before the range
        continue;
      }

      if (piece.startLineNumber > range.endLineNumber) {
        // this piece is after the range, so mark the spot before this piece
        // as a good insertion position and stop looping
        insertPosition ??= i;
        break;
      }

      // this piece might intersect with the range
      piece.removeTokens(range);

      if (piece.isEmpty) {
        // remove the piece if it became empty
        _pieces.removeAt(i);
        i--;
        continue;
      }

      if (piece.endLineNumber < range.startLineNumber) {
        // after removal, this piece is before the range
        continue;
      }

      if (piece.startLineNumber > range.endLineNumber) {
        // after removal, this piece is after the range
        insertPosition ??= i;
        continue;
      }

      // after removal, this piece contains the range
      final (:before, :after) = piece.split(range);
      if (before.isEmpty) {
        // this piece is actually after the range
        insertPosition ??= i;
        continue;
      }
      if (after.isEmpty) {
        // this piece is actually before the range
        continue;
      }
      _pieces.replaceRange(i, i + 1, [before, after]);
      i++;

      insertPosition ??= i;
    }

    _pieces.insertAll(insertPosition ?? _pieces.length, pieces);

    return range;
  }

  /// Room for the tokens of a line in [addSparseTokens], since a typed list
  /// takes long to allocate on the web.
  Uint32List _buffer = Uint32List(0);

  /// Returns [aTokens] with what the tokens of the line [lineNumber] say about
  /// colors and font styles.
  LineTokens addSparseTokens(int lineNumber, LineTokens aTokens) {
    if (aTokens.textLength == 0) {
      // Don't do anything for empty lines
      return aTokens;
    }

    if (_pieces.isEmpty) {
      return aTokens;
    }

    final bTokens = _pieces[_findFirstPieceWithLine(lineNumber)].getLineTokens(
      lineNumber,
    );

    if (bTokens == null) {
      return aTokens;
    }

    final aLen = aTokens.count;
    final bLen = bTokens.count;

    var aIndex = 0;
    // Each token from `a` ends once, and each one from `b` starts and ends once.
    final maxLength = 2 * (aLen + 2 * bLen);
    if (_buffer.length < maxLength) {
      _buffer = Uint32List(maxLength);
    }
    final result = _buffer;
    var resultLen = 0;
    var lastEndOffset = 0;

    void emitToken(int endOffset, int metadata) {
      if (endOffset <= lastEndOffset) {
        return;
      }
      lastEndOffset = endOffset;
      result[resultLen++] = endOffset;
      result[resultLen++] = metadata;
    }

    for (var bIndex = 0; bIndex < bLen; bIndex++) {
      // bTokens is not validated yet, but aTokens is. We want to make sure that
      // the LineTokens we return are valid, so we clamp the ranges to ensure
      // that.
      final bStartCharacter = math.min(
        bTokens.getStartCharacter(bIndex),
        aTokens.textLength,
      );
      final bEndCharacter = math.min(
        bTokens.getEndCharacter(bIndex),
        aTokens.textLength,
      );
      final bMetadata = bTokens.getMetadata(bIndex);
      final bMask = _semanticMask(bMetadata);

      int merge(TokenMetadata aMetadata) =>
          aMetadata & ~bMask | bMetadata & bMask;

      // push any token from `a` that is before `b`
      while (aIndex < aLen && aTokens.getEndOffset(aIndex) <= bStartCharacter) {
        emitToken(aTokens.getEndOffset(aIndex), aTokens.getMetadata(aIndex));
        aIndex++;
      }

      // push the token from `a` if it intersects the token from `b`
      if (aIndex < aLen && aTokens.getStartOffset(aIndex) < bStartCharacter) {
        emitToken(bStartCharacter, aTokens.getMetadata(aIndex));
      }

      // skip any tokens from `a` that are contained inside `b`
      while (aIndex < aLen && aTokens.getEndOffset(aIndex) < bEndCharacter) {
        emitToken(
          aTokens.getEndOffset(aIndex),
          merge(aTokens.getMetadata(aIndex)),
        );
        aIndex++;
      }

      if (aIndex < aLen) {
        emitToken(bEndCharacter, merge(aTokens.getMetadata(aIndex)));
        if (aTokens.getEndOffset(aIndex) == bEndCharacter) {
          // `a` ends exactly at the same spot as `b`!
          aIndex++;
        }
      } else {
        // push the token from `b`
        emitToken(
          bEndCharacter,
          merge(aTokens.getMetadata(math.max(0, aIndex - 1))),
        );
      }
    }

    // push the remaining tokens from `a`
    while (aIndex < aLen) {
      emitToken(aTokens.getEndOffset(aIndex), aTokens.getMetadata(aIndex));
      aIndex++;
    }

    return LineTokens(
      result.sublist(0, resultLen),
      aTokens.lineContent,
      _languageIdCodec,
    );
  }

  /// The bits of the metadata that a semantic token sets.
  static int _semanticMask(TokenMetadata metadata) =>
      (metadata & kSemanticUseItalic != 0 ? kItalicMask : 0) |
      (metadata & kSemanticUseBold != 0 ? kBoldMask : 0) |
      (metadata & kSemanticUseUnderline != 0 ? kUnderlineMask : 0) |
      (metadata & kSemanticUseStrikethrough != 0 ? kStrikethroughMask : 0) |
      (metadata & kSemanticUseForeground != 0 ? kForegroundMask : 0) |
      (metadata & kSemanticUseBackground != 0 ? kBackgroundMask : 0);

  /// Returns the index of the first piece with the line, or of a piece near it.
  int _findFirstPieceWithLine(int lineNumber) {
    var low = 0;
    var high = _pieces.length - 1;

    while (low < high) {
      var mid = low + (high - low) ~/ 2;

      if (_pieces[mid].endLineNumber < lineNumber) {
        low = mid + 1;
      } else if (_pieces[mid].startLineNumber > lineNumber) {
        high = mid - 1;
      } else {
        while (mid > low &&
            _pieces[mid - 1].startLineNumber <= lineNumber &&
            lineNumber <= _pieces[mid - 1].endLineNumber) {
          mid--;
        }
        return mid;
      }
    }

    return low;
  }

  /// Moves the tokens as the replacement of [range] by a text does.
  void acceptEdit(
    Range range, {
    required int eolCount,
    required int firstLineLength,
    required int lastLineLength,
    required int firstCharCode,
  }) {
    for (final piece in _pieces) {
      piece.acceptEdit(
        range,
        eolCount: eolCount,
        firstLineLength: firstLineLength,
        lastLineLength: lastLineLength,
        firstCharCode: firstCharCode,
      );
    }
    _pieces.removeWhere((piece) => piece.isEmpty);
  }
}
