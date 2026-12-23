import 'dart:math' as math;

import '../core/ranges/offset_range.dart';
import '../encoded_token_attributes.dart';
import '../languages.dart';
import 'line_tokens.dart';

/// This class represents a sequence of tokens.
/// Conceptually, each token has a length and a metadata number.
/// A token array might be used to annotate a string with metadata.
/// Use [TokenWithTextArrayBuilder] to efficiently create a token array.
///
/// TODO: Make this class more efficient (e.g. by using a Int32Array).
class TokenWithTextArray(final List<TokenWithTextInfo> _tokenInfo) {
  new fromLineTokens(LineTokens lineTokens)
    : this([
        for (var i = 0; i < lineTokens.count; i++)
          TokenWithTextInfo(
            lineTokens.getTokenText(i),
            lineTokens.getMetadata(i),
          ),
      ]);

  LineTokens toLineTokens(ILanguageIdCodec decoder) => .fromTextAndMetadata([
    for (final TokenWithTextInfo(:text, :metadata) in _tokenInfo)
      (text: text, metadata: metadata),
  ], decoder);

  void forEach(
    void Function(OffsetRange range, TokenWithTextInfo tokenInfo) callback,
  ) {
    var lengthSum = 0;
    for (final tokenInfo in _tokenInfo) {
      callback(.ofStartAndLength(lengthSum, tokenInfo.text.length), tokenInfo);
      lengthSum += tokenInfo.text.length;
    }
  }

  List<T> map<T>(
    T Function(OffsetRange range, TokenWithTextInfo tokenInfo) callback,
  ) {
    final result = <T>[];
    forEach((range, tokenInfo) => result.add(callback(range, tokenInfo)));
    return result;
  }

  /// Returns the tokens in [range], cut at its ends.
  TokenWithTextArray slice(OffsetRange range) {
    final result = <TokenWithTextInfo>[];
    var lengthSum = 0;
    for (final TokenWithTextInfo(:text, :metadata) in _tokenInfo) {
      final tokenStart = lengthSum;
      final tokenEndEx = tokenStart + text.length;
      if (tokenEndEx > range.start) {
        if (tokenStart >= range.endExclusive) {
          break;
        }

        final deltaBefore = math.max(0, range.start - tokenStart);
        final deltaAfter = math.max(0, tokenEndEx - range.endExclusive);

        result.add(
          TokenWithTextInfo(
            text.substring(deltaBefore, text.length - deltaAfter),
            metadata,
          ),
        );
      }

      lengthSum += text.length;
    }
    return TokenWithTextArray(result);
  }

  TokenWithTextArray append(TokenWithTextArray other) =>
      TokenWithTextArray([..._tokenInfo, ...other._tokenInfo]);
}

class const TokenWithTextInfo(final String text, final TokenMetadata metadata);

/// TODO: Make this class more efficient (e.g. by using a Int32Array).
class TokenWithTextArrayBuilder {
  final List<TokenWithTextInfo> _tokens = [];

  void add(String text, TokenMetadata metadata) =>
      _tokens.add(TokenWithTextInfo(text, metadata));

  TokenWithTextArray build() => TokenWithTextArray(_tokens);
}
