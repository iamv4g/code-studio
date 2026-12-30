import 'package:donaco/src/base/common/collation.dart';
import 'package:test/test.dart';

/// Every list is in the order in which `Intl.Collator('en')` of VS Code 1.151.1
/// sorts it. The scenario `collation` compares random texts of all scripts but Han
/// with Node.
void main() {
  /// Gives -1, 0 or 1. How far apart two texts are says nothing.
  Comparator<String> order() {
    final collation = Collation();
    return (a, b) => collation.compare(a, b).sign;
  }

  void check(List<String> texts) {
    final compare = order();
    for (var i = 0; i < texts.length; i++) {
      for (var j = 0; j < texts.length; j++) {
        expect(
          compare(texts[i], texts[j]),
          (i - j).sign,
          reason: '${texts[i]} and ${texts[j]}',
        );
      }
    }
  }

  test(
    'lines of code',
    () => check(const [
      '_foo',
      '\'x\'',
      '"x"',
      '{',
      '}',
      '//',
      '\$foo',
      'foo',
      'Foo',
      'FOO',
      'foo bar',
      'foo_bar',
      'foo-bar',
      'foo.bar',
      'foo1',
      'foo10',
      'foo2',
      'fooBar',
      'import a',
      'import A',
      'x',
    ]),
  );

  test(
    'Vietnamese',
    () => check(const [
      'am',
      'AM',
      'ám',
      'Ám',
      'àm',
      'ăm',
      'âm',
      'ấm',
      'ãm',
      'ảm',
      'ạm',
      'an',
      'da',
      'đa',
      'dz',
      'e',
      'ê',
      'ẹ',
      'ệ',
      'Ệ',
      'o',
      'ô',
      'ơ',
      'ở',
      'ợ',
      'ộ',
      'u',
      'ư',
      'ừ',
      'y',
    ]),
  );

  test(
    'letters with a place of their own',
    () => check(const [
      'ae',
      'æ',
      'af',
      'co-op',
      'CO-OP',
      'coop',
      'i',
      'İ',
      'ı',
      'j',
      'll',
      'l·l',
      'ĿL',
      'naive',
      'Naive',
      'naïve',
      'strasse',
      'straße',
      'strasz',
      'היי',
      'أنا',
      'انا',
      'عين',
      'ก',
      'กา',
      'เก',
      'แก',
      'ข',
      '가',
      '각',
      '갂',
      '나',
    ]),
  );

  // Not in the scenario: ICU has two orders of Han. Node has the one by radicals, in
  // which U+20000 stands beside U+4E00, and VS Code, like Chromium, the one of the
  // code points, with the extensions A and B behind all others.
  test(
    'Han with everything else',
    () => check(const [
      '_x',
      '-',
      '㈠',
      '😀',
      '々',
      'ー',
      '1',
      '10',
      '1中',
      '2',
      'a',
      'a中',
      'đ',
      'é',
      'z',
      'Z',
      'α',
      'я',
      'ไ',
      '한글',
      '한中',
      'か',
      'カ',
      'が',
      'ガ',
      'か中',
      'カ中',
      'ㄅ',
      'ꀀ',
      '\u{17000}',
      '\u{1b170}',
      '一',
      '\u{2f00}',
      '丁',
      '中',
      '中1',
      '中a',
      '中か',
      '中文',
      '㍻',
      '文',
      '漢',
      '漢あ',
      '漢字',
      '漢字1',
      '漢字a',
      '漢字か',
      '豈',
      '\u{3400}',
      '\u{4dbf}',
      '\u{20000}',
      '\u{2a6df}',
    ]),
  );

  // Characters in the order of their code points have no place in the table.
  test('the first and the last of each block, and those beside them', () {
    check([
      for (final codePoint in const [
        0x4dc0,
        0x4dff,
        0x1f600,
        0x61,
        0x33ff,
        0xac00,
        0xd7a3,
        0xa000,
        0x17000,
        0x187ff,
        0x18d00,
        0x18d1e,
        0x18800,
        0x18aff,
        0x18d80,
        0x18df2,
        0x1b170,
        0x1b2fb,
        0x18b00,
        0x18cd5,
        0x18cff,
        0x4e00,
        0xfa0d,
        0xfa2a,
        0x9fff,
        0xfa0e,
        0xfa29,
        0x3400,
        0x4dbf,
        0x20000,
        0x2a6df,
        0x2a700,
        0x2b81d,
        0x2b820,
        0x2cead,
        0x2ceb0,
        0x2ebe0,
        0x2ebf0,
        0x2ee5d,
        0x30000,
        0x3134a,
        0x31350,
        0x33479,
        0xabff,
        0xd7a4,
        0xe000,
        0x16fff,
        0x18cd6,
        0x18cfe,
        0x18d1f,
        0x18d7f,
        0x18df3,
        0x1b16f,
        0x1b2fc,
        0x1ffff,
        0x2a6e0,
        0x2a6ff,
        0x2b81e,
        0x2b81f,
        0x2ceae,
        0x2ceaf,
        0x2ebe1,
        0x2ebef,
        0x2ee5e,
        0x2ffff,
        0x3134b,
        0x3134f,
        0x3347a,
        0x10ffff,
      ])
        String.fromCharCode(codePoint),
    ]);
  });

  test('every character of ASCII that has a weight', () {
    check([
      ...'\t\n\v\f\r _-,;:!?.\'"()[]{}@*/\\&#%`^+<=>|~\$0123456789'.split(''),
      for (var i = 0; i < 26; i++) ...[
        String.fromCharCode(0x61 + i),
        String.fromCharCode(0x41 + i),
      ],
    ]);
  });

  test('ASCII beside other characters', () {
    final compare = order();
    // A control character has no weight, in ASCII and right behind it.
    expect(compare('a\u0000', 'a'), 0);
    expect(compare('a\u0080', 'a'), 0);
    expect(compare('\u0080', 'a'), -1);
    expect(compare('a\u0080', 'ab'), -1);
    // The first one behind the scripts whose runs are looked up at once.
    check([' ', '\u2000', 'a']);
    // A letter of two code units is one.
    expect(compare('\u{1d400}', 'ab'), -1);
    expect(compare('\u{1d400}', 'a'), 1);
    // The first sign that counts together with the letter before it.
    expect(compare('l\u00b7', 'l!'), -1);
    expect(compare('l\u00b7', '\u0140'), 0);
  });

  test('a syllable of Hangul is its parts', () {
    final compare = order();
    var syllable = 0xac00;
    for (var first = 0; first < 19; first++) {
      for (var vowel = 0; vowel < 21; vowel++) {
        for (var last = 0; last < 28; last++) {
          final parts = String.fromCharCodes([
            0x1100 + first,
            0x1161 + vowel,
            if (last > 0) 0x11a7 + last,
          ]);
          final whole = String.fromCharCode(syllable++);
          if (compare('$whole!', '$parts!') != 0) fail('$whole is not $parts');
        }
      }
    }
  });

  test('a letter of several parts can go on', () {
    final compare = order();
    // Kannada: the vowel sign O, and its length mark behind it.
    expect(compare('\u0cca\u0cd5', '\u0ccb'), 0);
    expect(compare('\u0cca\u0cd5a', '\u0ccba'), 0);
  });

  test('the same letters in another form are equal', () {
    final compare = order();
    for (final (a, b) in [
      ('é', 'e\u0301'),
      ('ệ', 'e\u0302\u0323'),
      ('ệ', 'e\u0323\u0302'),
      ('각', '\u1100\u1161\u11a8'),
      ('\uf900', '\u8c48'),
      // Characters without a weight.
      ('ab', 'a\u0000b'),
      ('ab', 'a\u00adb'),
      ('é', 'é\u200b'),
    ]) {
      expect(compare(a, b), 0, reason: '$a and $b');
      expect(compare(b, a), 0, reason: '$b and $a');
    }
  });

  test('a letter comes before an accent, and that before a capital', () {
    final compare = order();
    expect(compare('Éa', 'eb'), -1);
    expect(compare('éA', 'Éa'), -1);
    expect(compare('éa', 'Eb'), -1);
    expect(compare('Ea', 'éa'), -1);
  });

  test('marks count in their order, also those that stand apart', () {
    final compare = order();
    // The horn goes before the dot below, and makes a letter with the o.
    expect(compare('o\u0323\u031b', 'ợ'), 0);
    expect(compare('ọ\u031b', 'ợ'), 0);
    // Two vowels of Tibetan are one also with a mark between them.
    expect(compare('\u0f71\u0f39\u0f72', '\u0f73\u0f39'), 0);
    // Marks of several parts, at the start and after Han.
    expect(compare('\u0344\u0331', '\u0331\u0308\u0301'), 0);
    expect(compare('中\u0344\u0331', '中\u0331\u0308\u0301'), 0);
    expect(compare('\u1df0\u1dca', '\u1dca\u1df0'), 0);
    expect(compare('\u0f73\u0334', '\u0334\u0f73'), 0);
    // A sign that only stands for others is not taken apart.
    expect(compare('\ufc5e\u0334', '\ufc5e\u0301'), 1);
    // Three vowels, of which the last two are written as one.
    expect(compare('\u{1611e}\u{16123}', '\u{1611e}\u{1611e}\u{1611f}'), 0);
  });

  test('a vowel counts after its consonant', () {
    final compare = order();
    // Also when marks of the consonant and other letters are around them.
    expect(compare('เก\u0e48', 'เกa'), -1);
    expect(compare('ຫເກ', 'ຫກ'), 1);
    expect(compare('ຫເກ', 'ຫຂ'), -1);
    expect(compare('เ', 'ก'), 1);
    expect(compare('เa', 'ก'), 1);
  });

  test('every vowel that is written before its consonant', () {
    for (final (vowels, consonants) in const [
      ('\u0e40\u0e41\u0e42\u0e43\u0e44', [0xe01, 0xe2e]),
      (
        '\u0ec0\u0ec1\u0ec2\u0ec3\u0ec4',
        [
          ...[0xe81, 0xe82, 0xe84, 0xe86, 0xe8a, 0xe8c, 0xea3, 0xea5, 0xea7],
          ...[0xeae, 0xedc, 0xedf],
        ],
      ),
      ('\uaab5\uaab6\uaab9\uaabb\uaabc', [0xaa80, 0xaaaf]),
      ('\u19b5\u19b6\u19b7\u19ba', [0x1980, 0x19ab]),
    ]) {
      for (final vowel in vowels.split('')) {
        for (final consonant in consonants.map(String.fromCharCode)) {
          // Behind the consonant alone, before all others that begin with it.
          check([consonant, '$vowel$consonant', '$consonant\u{10ffff}']);
        }
      }
    }
  });

  test('a long run of accents does not take long', () {
    final compare = order();
    final accents = '\u0301' * 100000;
    expect(compare('a$accents', 'a$accents\u0300'), -1);
    expect(compare('a$accents\u0323', 'a\u0323$accents'), 0);
  });

  test('a character that Unicode does not have is behind the letters', () {
    // They stand right behind a letter that counts as several.
    for (final none in ['\u038b', '\u09de', '\u1fc5']) {
      check(['a', 'ω', '中', none]);
    }
  });

  test('the last letters of a script come before the next one', () {
    // Yi, Vai and Canadian Aboriginal, each with many letters in a row.
    for (final letter in ['\ua48c', '\ua60c', '\u166c']) {
      check(['a', letter, '中']);
    }
  });

  test('halves of a pair', () {
    final compare = order();
    expect(compare('\ud800', '\ud800'), 0);
    expect(compare('a\ud800', 'a'), 1);
    expect(compare('\ud800', 'z'), 1);
  });
}
