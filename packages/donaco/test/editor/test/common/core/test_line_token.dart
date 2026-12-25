import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';

/// A token on a line, up to [endIndex].
class const TestLineToken(final int endIndex, final TokenMetadata metadata);

/// Tokens that need not fit to a text.
class const TestLineTokens(final List<TestLineToken> _tokens)
    implements IViewLineTokens {
  @override
  int get count => _tokens.length;

  @override
  bool equals(IViewLineTokens other) {
    if (other is! TestLineTokens || other.count != count) {
      return false;
    }
    for (var i = 0; i < count; i++) {
      if (getEndOffset(i) != other.getEndOffset(i) ||
          getMetadata(i) != other.getMetadata(i)) {
        return false;
      }
    }
    return true;
  }

  @override
  int getEndOffset(int tokenIndex) => _tokens[tokenIndex].endIndex;

  @override
  TokenMetadata getMetadata(int tokenIndex) => _tokens[tokenIndex].metadata;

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
  ILanguageIdCodec get languageIdCodec => throw UnimplementedError();

  @override
  int findTokenIndexAtOffset(int offset) => throw UnimplementedError();

  @override
  String get lineContent => throw UnimplementedError();

  @override
  String getLanguageId(int tokenIndex) => throw UnimplementedError();

  @override
  String getTokenText(int tokenIndex) => throw UnimplementedError();

  @override
  void forEach(void Function(int tokenIndex) callback) =>
      throw UnimplementedError();
}
