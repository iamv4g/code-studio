import 'package:donaco/src/base/common/letter_case.dart';
import 'package:test/test.dart';

/// The same results on the VM as in a browser. The scenario `changeCase` compares
/// every character with JavaScript.
void main() {
  test('letters whose capital has several characters', () {
    expect(toUpperCase('straße ﬁn ŉ ᾳ ᾼ ᾧ'), 'STRASSE FIN ʼN ΑΙ ΑΙ ὯΙ');
    expect(toLowerCase('İSTANBUL'), 'i\u0307stanbul');
  });

  test('letters that came to Unicode later', () {
    expect(toUpperCase('ა ꭰ \u{1c8a} \u{104d8}x'), 'Ა Ꭰ \u{1c89} \u{104b0}X');
    expect(toLowerCase('Ა Ꭰ \u{1c89} \u{104b0}X'), 'ა ꭰ \u{1c8a} \u{104d8}x');
    // Its capital has another small letter.
    expect(toUpperCase('\u1c80'), 'В');
    expect(toLowerCase('В'), 'в');
  });

  test('a sigma at the end of a word', () {
    expect(toLowerCase('ΟΔΟΣ ΣΑΣ, Σ'), 'οδος σας, σ');
    // An accent or an apostrophe does not end a word.
    expect(toLowerCase("ΑΣ'Α ΑΣ\u0301 Α\u0301Σ"), "ασ'α ας\u0301 α\u0301ς");
    expect(toLowerCase('\u{10400}Σ Σ\u{10400}'), '\u{10428}ς σ\u{10428}');
    // Nor does the color of a skin, which has two units.
    expect(toLowerCase('ΑΣ\u{1f3fb}Α ΑΣ\u{1f3fb}'), 'ασ\u{1f3fb}α ας\u{1f3fb}');
  });

  test('what has one case stays', () {
    for (final text in ['', '中文 한글 😀 ª', '\ud800 \udc00', '1_2']) {
      expect(toUpperCase(text), text);
      expect(toLowerCase(text), text);
    }
  });

  test('the second time gives the same', () {
    for (var i = 0; i < 2; i++) {
      expect(toUpperCase('ßßéé\u{10428}é😀é'), 'SSSSÉÉ\u{10400}É😀É');
      expect(toLowerCase('İİÉÉ\u{10400}É😀É'), 'i\u0307i\u0307éé\u{10428}é😀é');
    }
  });

  test('halves of a letter stay', () {
    for (final text in ['\udca0é', 'é\ud806', '\ud806é\udcc0']) {
      expect(toUpperCase(text), text.replaceAll('é', 'É'));
      expect(toLowerCase(text), text);
    }
  });

  test('Vietnamese', () {
    expect(toUpperCase('đường phố Huế'), 'ĐƯỜNG PHỐ HUẾ');
    expect(toLowerCase('ĐƯỜNG PHỐ HUẾ'), 'đường phố huế');
  });
}
