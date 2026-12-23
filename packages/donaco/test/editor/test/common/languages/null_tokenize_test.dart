import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages/null_tokenize.dart';
import 'package:test/test.dart';

// No upstream test covers this file.
void main() {
  test('one token of a language without colors', () {
    final result = nullTokenizeEncoded(const LanguageId(5), null);
    expect(result.tokens, hasLength(2));
    expect(result.tokens.first, 0);
    expect(result.endState, same(kNullState));

    final metadata = TokenMetadata(result.tokens.last);
    expect(metadata.languageId, const LanguageId(5));
    expect(metadata.tokenType, StandardTokenType.other);
    expect(metadata.foreground, ColorId.defaultForeground);
    expect(metadata.background, ColorId.defaultBackground);
    expect(metadata.containsBalancedBrackets, isFalse);
  });

  test('the state goes on', () {
    final result = nullTokenize('a', kNullState);
    expect(result.endState, same(kNullState));
    expect(result.tokens.single.language, 'a');
    expect('${result.tokens.single}', '(0, )');
    expect(kNullState.equals(kNullState.clone()), isTrue);
  });
}
