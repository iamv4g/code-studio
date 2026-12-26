import 'dart:math' as math;
import 'dart:typed_data';

import '../../../base/common/errors.dart';
import '../core/clamped_substring.dart';
import '../core/position.dart';
import '../core/ranges/offset_range.dart';
import '../encoded_token_attributes.dart';
import '../languages.dart';
import '../model.dart';

/// The tokens of a line, or of a part of it, for the view.
abstract interface class IViewLineTokens {
  ILanguageIdCodec get languageIdCodec;
  bool equals(IViewLineTokens other);
  int get count;
  StandardTokenType getStandardTokenType(int tokenIndex);
  ColorId getForeground(int tokenIndex);
  int getEndOffset(int tokenIndex);
  String getClassName(int tokenIndex);
  String getInlineStyle(int tokenIndex, List<String> colorMap);
  TokenPresentation getPresentation(int tokenIndex);
  int findTokenIndexAtOffset(int offset);
  String get lineContent;
  TokenMetadata getMetadata(int tokenIndex);
  String getLanguageId(int tokenIndex);
  String getTokenText(int tokenIndex);
  void forEach(void Function(int tokenIndex) callback);
}

/// The tokens of a line.
///
/// For the token `i`, the list has its end offset at `_start + 2 * i` and its
/// metadata behind it.
class LineTokens.inBlock(
  final Uint32List _tokens,
  final int _start,
  @override final int count,
  final String _text,
  @override final ILanguageIdCodec languageIdCodec,
) implements IViewLineTokens {
  this {
    if ((count > 0 ? getEndOffset(count - 1) : 0) != _text.length) {
      onUnexpectedError(
        StateError('Token length and text length do not match!'),
      );
    }
  }

  /// Creates a line whose tokens are the whole list [tokens], the end offset and
  /// the metadata of each in turn.
  new(Uint32List tokens, String text, ILanguageIdCodec languageIdCodec)
    : this.inBlock(tokens, 0, tokens.length >>> 1, text, languageIdCodec);

  /// Creates one token with the default metadata for the whole line.
  new empty(String lineContent, ILanguageIdCodec decoder)
    : this(
        Uint32List(2)
          ..[0] = lineContent.length
          ..[1] = defaultTokenMetadata,
        lineContent,
        decoder,
      );

  /// Creates a line of the texts of [data], with a token for each.
  factory fromTextAndMetadata(
    List<({String text, TokenMetadata metadata})> data,
    ILanguageIdCodec decoder,
  ) {
    final fullText = StringBuffer();
    final tokens = Uint32List(data.length << 1);
    for (final (i, (:text, :metadata)) in data.indexed) {
      fullText.write(text);
      tokens[i << 1] = fullText.length;
      tokens[(i << 1) + 1] = metadata;
    }
    return LineTokens(tokens, fullText.toString(), decoder);
  }

  /// Turns the start offsets in [tokens] into end offsets.
  static void convertToEndOffset(Uint32List tokens, int lineTextLength) {
    final lastTokenIndex = (tokens.length >>> 1) - 1;
    if (lastTokenIndex < 0) {
      return;
    }
    for (var tokenIndex = 0; tokenIndex < lastTokenIndex; tokenIndex++) {
      tokens[tokenIndex << 1] = tokens[(tokenIndex + 1) << 1];
    }
    tokens[lastTokenIndex << 1] = lineTextLength;
  }

  /// Returns the index of the token that contains the offset [desiredIndex],
  /// among the [count] tokens that start at [start] in [tokens].
  static int findIndexInTokensArray(
    Uint32List tokens,
    int start,
    int count,
    int desiredIndex,
  ) {
    var low = 0;
    var high = count - 1;

    while (low < high) {
      final mid = low + (high - low) ~/ 2;
      final endOffset = tokens[start + (mid << 1)];

      if (endOffset == desiredIndex) {
        return mid + 1;
      } else if (endOffset < desiredIndex) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }

    return low;
  }

  /// The default colors, without a font style.
  static const defaultTokenMetadata = TokenMetadata(
    (ColorId.defaultForeground as int) << kForegroundOffset |
        (ColorId.defaultBackground as int) << kBackgroundOffset,
  );

  int get textLength => _text.length;

  @override
  bool equals(IViewLineTokens other) =>
      other is LineTokens &&
      slicedEquals(other, sliceFromTokenIndex: 0, sliceTokenCount: count);

  /// Whether [other] has the same text, the same number of tokens and the same
  /// tokens in the slice.
  bool slicedEquals(
    LineTokens other, {
    required int sliceFromTokenIndex,
    required int sliceTokenCount,
  }) {
    if (_text != other._text) {
      return false;
    }
    if (count != other.count) {
      return false;
    }
    final sliceEnd = sliceFromTokenIndex + sliceTokenCount;
    RangeError.checkValidRange(sliceFromTokenIndex, sliceEnd, count);
    final from = sliceFromTokenIndex << 1;
    final to = sliceEnd << 1;
    for (var i = from; i < to; i++) {
      if (_tokens[_start + i] != other._tokens[other._start + i]) {
        return false;
      }
    }
    return true;
  }

  @override
  String get lineContent => _text;

  int getStartOffset(int tokenIndex) =>
      tokenIndex > 0 ? getEndOffset(tokenIndex - 1) : 0;

  /// Returns the metadata of a token, or 0 after the last one.
  ///
  /// A line can be without tokens, and [findTokenIndexAtOffset] still returns 0
  /// for it.
  @override
  TokenMetadata getMetadata(int tokenIndex) {
    if (tokenIndex >= count) {
      return const TokenMetadata(0);
    }
    if (tokenIndex < 0) {
      _throwNoToken(tokenIndex);
    }
    return TokenMetadata(_tokens[_start + (tokenIndex << 1) + 1]);
  }

  @override
  String getLanguageId(int tokenIndex) =>
      languageIdCodec.decodeLanguageId(getMetadata(tokenIndex).languageId);

  @override
  StandardTokenType getStandardTokenType(int tokenIndex) =>
      getMetadata(tokenIndex).tokenType;

  @override
  ColorId getForeground(int tokenIndex) => getMetadata(tokenIndex).foreground;

  @override
  String getClassName(int tokenIndex) => getMetadata(tokenIndex).className;

  @override
  String getInlineStyle(int tokenIndex, List<String> colorMap) =>
      getMetadata(tokenIndex).getInlineStyle(colorMap);

  @override
  TokenPresentation getPresentation(int tokenIndex) =>
      getMetadata(tokenIndex).presentation;

  @override
  int getEndOffset(int tokenIndex) {
    if (tokenIndex < 0 || tokenIndex >= count) {
      _throwNoToken(tokenIndex);
    }
    return _tokens[_start + (tokenIndex << 1)];
  }

  /// The list also has the tokens of other lines, so that it would not notice
  /// the wrong index.
  ///
  /// Not [RangeError.checkValidIndex], which costs the VM 27 ns for the 8 tokens
  /// of a line.
  Never _throwNoToken(int tokenIndex) =>
      throw RangeError.index(tokenIndex, this, null, null, count);

  /// Find the token containing offset [offset].
  @override
  int findTokenIndexAtOffset(int offset) =>
      findIndexInTokensArray(_tokens, _start, count, offset);

  IViewLineTokens inflate() => this;

  /// Returns the part from [startOffset] to [endOffset], whose offsets start at
  /// [deltaOffset].
  IViewLineTokens sliceAndInflate(
    int startOffset,
    int endOffset,
    int deltaOffset,
  ) => _SliceLineTokens(this, startOffset, endOffset, deltaOffset);

  IViewLineTokens sliceZeroCopy(OffsetRange range) =>
      sliceAndInflate(range.start, range.endExclusive, 0);

  /// Returns these tokens with [insertTokens] between them, which must be
  /// sorted by offset.
  LineTokens withInserted(
    List<({int offset, String text, TokenMetadata tokenMetadata})> insertTokens,
  ) {
    if (insertTokens.isEmpty) {
      return this;
    }

    var nextOriginalTokenIdx = 0;
    var nextInsertTokenIdx = 0;
    final text = StringBuffer();
    final newTokens = <int>[];

    var originalEndOffset = 0;
    while (true) {
      final nextOriginalTokenEndOffset = nextOriginalTokenIdx < count
          ? getEndOffset(nextOriginalTokenIdx)
          : null;
      final nextInsertToken = nextInsertTokenIdx < insertTokens.length
          ? insertTokens[nextInsertTokenIdx]
          : null;

      if (nextOriginalTokenEndOffset != null &&
          (nextInsertToken == null ||
              nextOriginalTokenEndOffset <= nextInsertToken.offset)) {
        // original token ends before next insert token
        text.write(
          _text.clampedSubstring(originalEndOffset, nextOriginalTokenEndOffset),
        );
        newTokens
          ..add(text.length)
          ..add(getMetadata(nextOriginalTokenIdx));
        nextOriginalTokenIdx++;
        originalEndOffset = nextOriginalTokenEndOffset;
      } else if (nextInsertToken != null) {
        if (nextInsertToken.offset > originalEndOffset) {
          // insert token is in the middle of the next token.
          text.write(
            _text.clampedSubstring(originalEndOffset, nextInsertToken.offset),
          );
          newTokens
            ..add(text.length)
            ..add(getMetadata(nextOriginalTokenIdx));
          originalEndOffset = nextInsertToken.offset;
        }

        text.write(nextInsertToken.text);
        newTokens
          ..add(text.length)
          ..add(nextInsertToken.tokenMetadata);
        nextInsertTokenIdx++;
      } else {
        break;
      }
    }

    return LineTokens(.fromList(newTokens), text.toString(), languageIdCodec);
  }

  /// Returns the tokens in [range], cut at its ends.
  TokenArray getTokensInRange(OffsetRange range) {
    final builder = TokenArrayBuilder();
    if (count == 0) {
      return builder.build();
    }

    final startTokenIndex = findTokenIndexAtOffset(range.start);
    final endTokenIndex = findTokenIndexAtOffset(range.endExclusive);

    for (
      var tokenIndex = startTokenIndex;
      tokenIndex <= endTokenIndex;
      tokenIndex++
    ) {
      final tokenRange = OffsetRange(
        getStartOffset(tokenIndex),
        getEndOffset(tokenIndex),
      );
      final length = tokenRange.intersectionLength(range);
      if (length > 0) {
        builder.add(length, getMetadata(tokenIndex));
      }
    }

    return builder.build();
  }

  @override
  String getTokenText(int tokenIndex) => _text.clampedSubstring(
    getStartOffset(tokenIndex),
    getEndOffset(tokenIndex),
  );

  @override
  void forEach(void Function(int tokenIndex) callback) {
    for (var tokenIndex = 0; tokenIndex < count; tokenIndex++) {
      callback(tokenIndex);
    }
  }

  @override
  String toString() => [
    for (var i = 0; i < count; i++) '[${getTokenText(i)}]{${getClassName(i)}}',
  ].join();
}

class _SliceLineTokens(
  final LineTokens _source,
  final int _startOffset,
  final int _endOffset,
  final int _deltaOffset,
) implements IViewLineTokens {
  this {
    var count = 0;
    for (var i = _firstTokenIndex; i < _source.count; i++) {
      if (_source.getStartOffset(i) >= _endOffset) {
        break;
      }
      count++;
    }
    this.count = count;
  }

  final int _firstTokenIndex = _source.findTokenIndexAtOffset(_startOffset);

  @override
  late final int count;

  @override
  ILanguageIdCodec get languageIdCodec => _source.languageIdCodec;

  @override
  TokenMetadata getMetadata(int tokenIndex) =>
      _source.getMetadata(_firstTokenIndex + tokenIndex);

  @override
  String getLanguageId(int tokenIndex) =>
      _source.getLanguageId(_firstTokenIndex + tokenIndex);

  @override
  String get lineContent =>
      _source.lineContent.clampedSubstring(_startOffset, _endOffset);

  @override
  bool equals(IViewLineTokens other) =>
      other is _SliceLineTokens &&
      _startOffset == other._startOffset &&
      _endOffset == other._endOffset &&
      _deltaOffset == other._deltaOffset &&
      _source.slicedEquals(
        other._source,
        sliceFromTokenIndex: _firstTokenIndex,
        sliceTokenCount: count,
      );

  @override
  StandardTokenType getStandardTokenType(int tokenIndex) =>
      _source.getStandardTokenType(_firstTokenIndex + tokenIndex);

  @override
  ColorId getForeground(int tokenIndex) =>
      _source.getForeground(_firstTokenIndex + tokenIndex);

  @override
  int getEndOffset(int tokenIndex) {
    final tokenEndOffset = _source.getEndOffset(_firstTokenIndex + tokenIndex);
    return math.min(_endOffset, tokenEndOffset) - _startOffset + _deltaOffset;
  }

  @override
  String getClassName(int tokenIndex) =>
      _source.getClassName(_firstTokenIndex + tokenIndex);

  @override
  String getInlineStyle(int tokenIndex, List<String> colorMap) =>
      _source.getInlineStyle(_firstTokenIndex + tokenIndex, colorMap);

  @override
  TokenPresentation getPresentation(int tokenIndex) =>
      _source.getPresentation(_firstTokenIndex + tokenIndex);

  @override
  int findTokenIndexAtOffset(int offset) =>
      _source.findTokenIndexAtOffset(offset + _startOffset - _deltaOffset) -
      _firstTokenIndex;

  @override
  String getTokenText(int tokenIndex) {
    final adjustedTokenIndex = _firstTokenIndex + tokenIndex;
    final tokenStartOffset = _source.getStartOffset(adjustedTokenIndex);
    final tokenEndOffset = _source.getEndOffset(adjustedTokenIndex);
    var text = _source.getTokenText(adjustedTokenIndex);
    if (tokenStartOffset < _startOffset) {
      text = text.clampedSubstring(
        _startOffset - tokenStartOffset,
        text.length,
      );
    }
    if (tokenEndOffset > _endOffset) {
      text = text.clampedSubstring(
        0,
        text.length - (tokenEndOffset - _endOffset),
      );
    }
    return text;
  }

  @override
  void forEach(void Function(int tokenIndex) callback) {
    for (var tokenIndex = 0; tokenIndex < count; tokenIndex++) {
      callback(tokenIndex);
    }
  }
}

/// Returns the type of the token at [position], or null if it is not cheap to
/// find out.
StandardTokenType? getStandardTokenTypeAtPosition(
  ITextModel model,
  Position position,
) {
  final lineNumber = position.lineNumber;
  if (!model.tokenization.isCheapToTokenize(lineNumber)) {
    return null;
  }
  model.tokenization.forceTokenization(lineNumber);
  final lineTokens = model.tokenization.getLineTokens(lineNumber);
  final tokenIndex = lineTokens.findTokenIndexAtOffset(position.column - 1);
  return lineTokens.getStandardTokenType(tokenIndex);
}

/// This class represents a sequence of tokens.
/// Conceptually, each token has a length and a metadata number.
/// A token array might be used to annotate a string with metadata.
/// Use [TokenArrayBuilder] to efficiently create a token array.
///
/// TODO: Make this class more efficient (e.g. by using a Int32Array).
class TokenArray(final List<TokenInfo> _tokenInfo) {
  new fromLineTokens(LineTokens lineTokens)
    : this([
        for (var i = 0; i < lineTokens.count; i++)
          TokenInfo(
            lineTokens.getEndOffset(i) - lineTokens.getStartOffset(i),
            lineTokens.getMetadata(i),
          ),
      ]);

  LineTokens toLineTokens(String lineContent, ILanguageIdCodec decoder) =>
      .fromTextAndMetadata(
        map(
          (range, token) =>
              (text: range.substring(lineContent), metadata: token.metadata),
        ),
        decoder,
      );

  void forEach(void Function(OffsetRange range, TokenInfo tokenInfo) callback) {
    var lengthSum = 0;
    for (final tokenInfo in _tokenInfo) {
      callback(.ofStartAndLength(lengthSum, tokenInfo.length), tokenInfo);
      lengthSum += tokenInfo.length;
    }
  }

  List<T> map<T>(T Function(OffsetRange range, TokenInfo tokenInfo) callback) {
    final result = <T>[];
    forEach((range, tokenInfo) => result.add(callback(range, tokenInfo)));
    return result;
  }

  /// Returns the tokens in [range], cut at its ends.
  TokenArray slice(OffsetRange range) {
    final result = <TokenInfo>[];
    var lengthSum = 0;
    for (final tokenInfo in _tokenInfo) {
      final tokenStart = lengthSum;
      final tokenEndEx = tokenStart + tokenInfo.length;
      if (tokenEndEx > range.start) {
        if (tokenStart >= range.endExclusive) {
          break;
        }

        final deltaBefore = math.max(0, range.start - tokenStart);
        final deltaAfter = math.max(0, tokenEndEx - range.endExclusive);

        result.add(
          TokenInfo(
            tokenInfo.length - deltaBefore - deltaAfter,
            tokenInfo.metadata,
          ),
        );
      }

      lengthSum += tokenInfo.length;
    }
    return TokenArray(result);
  }

  TokenArray append(TokenArray other) =>
      TokenArray([..._tokenInfo, ...other._tokenInfo]);
}

class const TokenInfo(final int length, final TokenMetadata metadata);

/// TODO: Make this class more efficient (e.g. by using a Int32Array).
class TokenArrayBuilder {
  final List<TokenInfo> _tokens = [];

  void add(int length, TokenMetadata metadata) =>
      _tokens.add(TokenInfo(length, metadata));

  TokenArray build() => TokenArray(_tokens);
}
