import 'package:dextmate/src/encoded_token_attributes.dart';
import 'package:test/test.dart';

void main() {
  test('has each part at the place that editors know', () {
    int numberOf(EncodedTokenAttributes attributes) => attributes.value;
    const none = EncodedTokenAttributes(0);
    expect(numberOf(none), 0);
    expect(numberOf(none.copyWith(languageId: 1)), 1);
    expect(numberOf(none.copyWith(tokenType: .comment)), 1 << 8);
    expect(numberOf(none.copyWith(containsBalancedBrackets: true)), 1 << 10);
    expect(numberOf(none.copyWith(fontStyle: .italic)), 1 << 11);
    expect(numberOf(none.copyWith(foreground: 1)), 1 << 15);
    // Not negative, also where 32 bits have a sign.
    expect(numberOf(none.copyWith(background: 255)), 0xff000000);
  });

  test('leaves what is not given', () {
    const all = EncodedTokenAttributes(0xffffffff);
    expect(all.copyWith(), 0xffffffff);
    expect(all.copyWith(tokenType: .other).tokenType, StandardTokenType.other);
    expect(all.copyWith(fontStyle: .none), 0xffffffff & ~0x7800);
  });

  test('a number that is too large changes nothing beside it', () {
    const none = EncodedTokenAttributes(0);
    expect(none.copyWith(languageId: 0x101), 1);
    expect(none.copyWith(foreground: 0x201), 1 << 15);
    expect(none.copyWith(background: 0x101), 1 << 24);
    expect(none.copyWith(fontStyle: const FontStyle(0x11)), 1 << 11);
  });

  test('a style has those that were joined', () {
    final style = FontStyle.bold | .underline;
    expect(style.contains(.bold), isTrue);
    expect(style.contains(.italic), isFalse);
    expect(style.contains(FontStyle.italic | .underline), isTrue);
  });
}
