import 'dart:math' as math;
import 'dart:typed_data';

import 'package:collection/collection.dart';

import '../core/position.dart';
import '../core/range.dart';
import '../encoded_token_attributes.dart';
import '../languages.dart';
import '../model.dart';
import 'contiguous_multiline_tokens.dart';
import 'contiguous_tokens_editing.dart';
import 'line_tokens.dart';

/// Represents contiguous tokens in a text model.
class ContiguousTokensStore(final ILanguageIdCodec _languageIdCodec) {
  /// The tokens of each line, or null where they are not known. The lines after
  /// the last element have none either.
  List<Uint32List?> _lineTokens = [];

  void flush() => _lineTokens = [];

  bool get hasTokens => _lineTokens.isNotEmpty;

  /// Returns the tokens of a line with the text [lineText].
  LineTokens getTokens(
    String topLevelLanguageId,
    int lineIndex,
    String lineText,
  ) {
    final rawLineTokens = _lineTokens.elementAtOrNull(lineIndex);
    return LineTokens(
      rawLineTokens != null && rawLineTokens.isNotEmpty
          ? rawLineTokens
          : _defaultTokens(
              _languageIdCodec.encodeLanguageId(topLevelLanguageId),
              lineText.length,
            ),
      lineText,
      _languageIdCodec,
    );
  }

  static Uint32List _massageTokens(
    LanguageId topLevelLanguageId,
    int lineTextLength,
    Uint32List? tokens,
  ) {
    final hasTokens = tokens != null && tokens.isNotEmpty;

    if (lineTextLength == 0) {
      final hasDifferentLanguageId =
          hasTokens &&
          TokenMetadata(tokens[1]).languageId != topLevelLanguageId;
      if (!hasDifferentLanguageId) {
        return kEmptyLineTokens;
      }
    }

    if (!hasTokens) {
      return _defaultTokens(topLevelLanguageId, lineTextLength);
    }

    // Ensure the last token covers the end of the text
    tokens[tokens.length - 2] = lineTextLength;
    return tokens;
  }

  /// Stores [tokens] for a line, and changes them so that they end with its
  /// text. Returns whether the line had others before.
  bool setTokens(
    String topLevelLanguageId,
    int lineIndex,
    int lineTextLength,
    Uint32List? tokens,
  ) {
    tokens = _massageTokens(
      _languageIdCodec.encodeLanguageId(topLevelLanguageId),
      lineTextLength,
      tokens,
    );
    while (lineIndex >= _lineTokens.length) {
      _lineTokens.add(null);
    }
    final oldTokens = _lineTokens[lineIndex];
    _lineTokens[lineIndex] = tokens;
    return !const ListEquality<int>().equals(oldTokens, tokens);
  }

  /// Moves the tokens as the replacement of [range] by a text does.
  void acceptEdit(
    Range range, {
    required int eolCount,
    required int firstLineLength,
  }) {
    _acceptDeleteRange(range);
    _acceptInsertText(range.startPosition, eolCount, firstLineLength);
  }

  void _acceptDeleteRange(Range range) {
    final firstLineIndex = range.startLineNumber - 1;
    if (firstLineIndex >= _lineTokens.length) {
      return;
    }

    if (range.startLineNumber == range.endLineNumber) {
      _lineTokens[firstLineIndex] = deleteLineTokens(
        _lineTokens[firstLineIndex],
        range.startColumn - 1,
        range.endColumn - 1,
      );
      return;
    }

    // Take remaining text on last line and append it to remaining text on first
    // line
    _lineTokens[firstLineIndex] = joinLineTokens(
      deleteLineTokensEnding(
        _lineTokens[firstLineIndex],
        range.startColumn - 1,
      ),
      deleteLineTokensBeginning(
        _lineTokens.elementAtOrNull(range.endLineNumber - 1),
        range.endColumn - 1,
      ),
    );

    // Delete middle lines
    _lineTokens.removeRange(
      range.startLineNumber,
      math.min(range.endLineNumber, _lineTokens.length),
    );
  }

  void _acceptInsertText(Position position, int eolCount, int firstLineLength) {
    if (eolCount == 0 && firstLineLength == 0) {
      // Nothing to insert
      return;
    }

    final lineIndex = position.lineNumber - 1;
    if (lineIndex >= _lineTokens.length) {
      return;
    }

    if (eolCount > 0) {
      _lineTokens[lineIndex] = deleteLineTokensEnding(
        _lineTokens[lineIndex],
        position.column - 1,
      );
      _lineTokens.insertAll(
        position.lineNumber,
        List<Uint32List?>.filled(eolCount, null),
      );
    }
    _lineTokens[lineIndex] = insertIntoLineTokens(
      _lineTokens[lineIndex],
      position.column - 1,
      firstLineLength,
    );
  }

  /// Stores the tokens of all lines of [tokens], and returns the line numbers
  /// from the first to the last change of each element that changed something.
  List<({int fromLineNumber, int toLineNumber})> setMultilineTokens(
    List<ContiguousMultilineTokens> tokens,
    ITextModel textModel,
  ) {
    final ranges = <({int fromLineNumber, int toLineNumber})>[];
    for (final element in tokens) {
      int? minChangedLineNumber;
      for (
        var lineNumber = element.startLineNumber;
        lineNumber <= element.endLineNumber;
        lineNumber++
      ) {
        final lineHasChange = setTokens(
          textModel.languageId,
          lineNumber - 1,
          textModel.getLineLength(lineNumber),
          element.getLineTokens(lineNumber),
        );
        if (lineHasChange) {
          minChangedLineNumber ??= lineNumber;
        }
      }
      if (minChangedLineNumber != null) {
        ranges.add((
          fromLineNumber: minChangedLineNumber,
          toLineNumber: element.endLineNumber,
        ));
      }
    }
    return ranges;
  }

  static Uint32List _defaultTokens(
    LanguageId topLevelLanguageId,
    int lineTextLength,
  ) => Uint32List(2)
    ..[0] = lineTextLength
    ..[1] =
        LineTokens.defaultTokenMetadata |
        // The language is in the lowest bits, at kLanguageIdOffset 0.
        topLevelLanguageId.value |
        // If there is no grammar, we just take a guess and try to match
        // brackets.
        kBalancedBracketsMask;
}
