// Upstream: src/vs/base/test/common/strings.test.ts

import 'package:donaco/src/base/common/strings.dart' as strings;
import 'package:test/test.dart';

void main() {
  group('Strings', () {
    test('equalsIgnoreCase', () {
      expect(strings.equalsIgnoreCase('', ''), true);
      expect(strings.equalsIgnoreCase('', '1'), false);
      expect(strings.equalsIgnoreCase('1', ''), false);

      expect(strings.equalsIgnoreCase('a', 'a'), true);
      expect(strings.equalsIgnoreCase('abc', 'Abc'), true);
      expect(strings.equalsIgnoreCase('abc', 'ABC'), true);
      expect(strings.equalsIgnoreCase('Höhenmeter', 'HÖhenmeter'), true);
      expect(strings.equalsIgnoreCase('ÖL', 'Öl'), true);
    });

    test('equals', () {
      expect(strings.equals(null, 'abc'), false);
      expect(strings.equals('abc', null), false);
      expect(strings.equals(null, null), true);
      expect(strings.equals('', ''), true);
      expect(strings.equals('a', 'a'), true);
      expect(strings.equals('abc', 'Abc'), false);
      expect(strings.equals('abc', 'ABC', ignoreCase: true), true);
      expect(strings.equals('Höhenmeter', 'HÖhenmeter'), false);
      expect(strings.equals('ÖL', 'Öl'), false);
      expect(strings.equals('ÖL', 'Öl', ignoreCase: true), true);
    });

    test('startsWithIgnoreCase', () {
      expect(strings.startsWithIgnoreCase('', ''), true);
      expect(strings.startsWithIgnoreCase('', '1'), false);
      expect(strings.startsWithIgnoreCase('1', ''), true);

      expect(strings.startsWithIgnoreCase('a', 'a'), true);
      expect(strings.startsWithIgnoreCase('abc', 'Abc'), true);
      expect(strings.startsWithIgnoreCase('abc', 'ABC'), true);
      expect(strings.startsWithIgnoreCase('Höhenmeter', 'HÖhenmeter'), true);
      expect(strings.startsWithIgnoreCase('ÖL', 'Öl'), true);

      expect(strings.startsWithIgnoreCase('alles klar', 'a'), true);
      expect(strings.startsWithIgnoreCase('alles klar', 'A'), true);
      expect(strings.startsWithIgnoreCase('alles klar', 'alles k'), true);
      expect(strings.startsWithIgnoreCase('alles klar', 'alles K'), true);
      expect(strings.startsWithIgnoreCase('alles klar', 'ALLES K'), true);
      expect(strings.startsWithIgnoreCase('alles klar', 'alles klar'), true);
      expect(strings.startsWithIgnoreCase('alles klar', 'ALLES KLAR'), true);

      expect(strings.startsWithIgnoreCase('alles klar', ' ALLES K'), false);
      expect(strings.startsWithIgnoreCase('alles klar', 'ALLES K '), false);
      expect(strings.startsWithIgnoreCase('alles klar', 'öALLES K '), false);
      expect(strings.startsWithIgnoreCase('alles klar', ' '), false);
      expect(strings.startsWithIgnoreCase('alles klar', 'ö'), false);
    });

    test('endsWithIgnoreCase', () {
      expect(strings.endsWithIgnoreCase('', ''), true);
      expect(strings.endsWithIgnoreCase('', '1'), false);
      expect(strings.endsWithIgnoreCase('1', ''), true);

      expect(strings.endsWithIgnoreCase('abcd', 'abcde'), false);

      expect(strings.endsWithIgnoreCase('a', 'a'), true);
      expect(strings.endsWithIgnoreCase('abc', 'Abc'), true);
      expect(strings.endsWithIgnoreCase('abc', 'ABC'), true);
      expect(strings.endsWithIgnoreCase('Höhenmeter', 'HÖhenmeter'), true);
      expect(strings.endsWithIgnoreCase('ÖL', 'Öl'), true);

      expect(strings.endsWithIgnoreCase('alles klar', 'r'), true);
      expect(strings.endsWithIgnoreCase('alles klar', 'R'), true);
      expect(strings.endsWithIgnoreCase('alles klar', 's klar'), true);
      expect(strings.endsWithIgnoreCase('alles klar', 'S klar'), true);
      expect(strings.endsWithIgnoreCase('alles klar', 'S KLAR'), true);
      expect(strings.endsWithIgnoreCase('alles klar', 'alles klar'), true);
      expect(strings.endsWithIgnoreCase('alles klar', 'ALLES KLAR'), true);

      expect(strings.endsWithIgnoreCase('alles klar', 'S KLAR '), false);
      expect(strings.endsWithIgnoreCase('alles klar', ' S KLAR'), false);
      expect(strings.endsWithIgnoreCase('alles klar', 'S KLARö'), false);
      expect(strings.endsWithIgnoreCase('alles klar', ' '), false);
      expect(strings.endsWithIgnoreCase('alles klar', 'ö'), false);
    });

    test('compareIgnoreCase', () {
      void assertCompareIgnoreCase(String a, String b, [bool recurse = true]) {
        final actual = strings.compareIgnoreCase(a, b);

        final expected = a.toLowerCase().compareTo(b.toLowerCase());
        expect(actual.sign, expected.sign, reason: '$a <> $b');

        if (recurse) {
          assertCompareIgnoreCase(b, a, false);
        }
      }

      assertCompareIgnoreCase('', '');
      assertCompareIgnoreCase('abc', 'ABC');
      assertCompareIgnoreCase('abc', 'ABc');
      assertCompareIgnoreCase('abc', 'ABcd');
      assertCompareIgnoreCase('abc', 'abcd');
      assertCompareIgnoreCase('foo', 'föo');
      assertCompareIgnoreCase('Code', 'code');
      assertCompareIgnoreCase('Code', 'cöde');

      assertCompareIgnoreCase('B', 'a');
      assertCompareIgnoreCase('a', 'B');
      assertCompareIgnoreCase('b', 'a');
      assertCompareIgnoreCase('a', 'b');

      assertCompareIgnoreCase('aa', 'ab');
      assertCompareIgnoreCase('aa', 'aB');
      assertCompareIgnoreCase('aa', 'aA');
      assertCompareIgnoreCase('a', 'aa');
      assertCompareIgnoreCase('ab', 'aA');
      assertCompareIgnoreCase('O', '/');
    });

    test('compareIgnoreCase (substring)', () {
      void assertCompareIgnoreCase(
        String a,
        String b,
        int aStart,
        int aEnd,
        int bStart,
        int bEnd, [
        bool recurse = true,
      ]) {
        final actual = strings.compareSubstringIgnoreCase(
          a,
          b,
          aStart: aStart,
          aEnd: aEnd,
          bStart: bStart,
          bEnd: bEnd,
        );

        final expected = a
            .substring(aStart, aEnd)
            .toLowerCase()
            .compareTo(b.substring(bStart, bEnd).toLowerCase());
        expect(actual.sign, expected.sign, reason: '$a <> $b');

        if (recurse) {
          assertCompareIgnoreCase(b, a, bStart, bEnd, aStart, aEnd, false);
        }
      }

      assertCompareIgnoreCase('', '', 0, 0, 0, 0);
      assertCompareIgnoreCase('abc', 'ABC', 0, 1, 0, 1);
      assertCompareIgnoreCase('abc', 'Aabc', 0, 3, 1, 4);
      assertCompareIgnoreCase('abcABc', 'ABcd', 3, 6, 0, 4);
      assertCompareIgnoreCase('fluentui', 'fluentu\u0130', 0, 8, 0, 8);
    });

    test('format', () {
      expect(strings.format('Foo Bar'), 'Foo Bar');
      expect(strings.format('Foo {0} Bar'), 'Foo {0} Bar');
      expect(strings.format('Foo {0} Bar', ['yes']), 'Foo yes Bar');
      expect(strings.format('Foo {0} Bar {0}', ['yes']), 'Foo yes Bar yes');
      expect(
        strings.format('Foo {0} Bar {1}{2}', ['yes']),
        'Foo yes Bar {1}{2}',
      );
      // Upstream passes `undefined` here and expects its name.
      expect(
        strings.format('Foo {0} Bar {1}{2}', ['yes', null]),
        'Foo yes Bar null{2}',
      );
      expect(
        strings.format('Foo {0} Bar {1}{2}', ['yes', 5, false]),
        'Foo yes Bar 5false',
      );
      expect(
        strings.format('Foo {0} Bar. {1}', ['(foo)', '.test']),
        'Foo (foo) Bar. .test',
      );
    });

    test('escape', () {
      expect(strings.escape(''), '');
      expect(strings.escape('foo'), 'foo');
      expect(strings.escape('foo bar'), 'foo bar');
      expect(strings.escape('<foo bar>'), '&lt;foo bar&gt;');
      expect(
        strings.escape('<foo>Hello</foo>'),
        '&lt;foo&gt;Hello&lt;/foo&gt;',
      );
    });

    test('ltrim', () {
      expect(strings.ltrim('foo', 'f'), 'oo');
      expect(strings.ltrim('foo', 'o'), 'foo');
      expect(strings.ltrim('http://www.test.de', 'http://'), 'www.test.de');
      expect(strings.ltrim('/foo/', '/'), 'foo/');
      expect(strings.ltrim('//foo/', '/'), 'foo/');
      expect(strings.ltrim('/', ''), '/');
      expect(strings.ltrim('/', '/'), '');
      expect(strings.ltrim('///', '/'), '');
      expect(strings.ltrim('', ''), '');
      expect(strings.ltrim('', '/'), '');
      // Multi-character needle with consecutive repetitions
      expect(strings.ltrim('---hello', '---'), 'hello');
      expect(strings.ltrim('------hello', '---'), 'hello');
      expect(strings.ltrim('---------hello', '---'), 'hello');
      expect(strings.ltrim('hello---', '---'), 'hello---');
    });

    test('rtrim', () {
      expect(strings.rtrim('foo', 'o'), 'f');
      expect(strings.rtrim('foo', 'f'), 'foo');
      expect(strings.rtrim('http://www.test.de', '.de'), 'http://www.test');
      expect(strings.rtrim('/foo/', '/'), '/foo');
      expect(strings.rtrim('/foo//', '/'), '/foo');
      expect(strings.rtrim('/', ''), '/');
      expect(strings.rtrim('/', '/'), '');
      expect(strings.rtrim('///', '/'), '');
      expect(strings.rtrim('', ''), '');
      expect(strings.rtrim('', '/'), '');
      // Multi-character needle with consecutive repetitions (bug fix)
      expect(strings.rtrim('hello---', '---'), 'hello');
      expect(strings.rtrim('hello------', '---'), 'hello');
      expect(strings.rtrim('hello---------', '---'), 'hello');
      expect(strings.rtrim('---hello', '---'), '---hello');
      expect(strings.rtrim('hello world${'---' * 10}', '---'), 'hello world');
      expect(strings.rtrim('path/to/file///', '//'), 'path/to/file/');
    });

    test('trim', () {
      expect(strings.trim(' foo '), 'foo');
      expect(strings.trim('  foo'), 'foo');
      expect(strings.trim('bar  '), 'bar');
      expect(strings.trim('   '), '');
      expect(strings.trim('foo bar', 'bar'), 'foo ');
    });

    test('trimWhitespace', () {
      expect(' foo '.trim(), 'foo');
      expect('	 foo	'.trim(), 'foo');
      expect('  foo'.trim(), 'foo');
      expect('bar  '.trim(), 'bar');
      expect('   '.trim(), '');
      expect(' 	  '.trim(), '');
    });

    test('lastNonWhitespaceIndex', () {
      expect(strings.lastNonWhitespaceIndex('abc  \t \t '), 2);
      expect(strings.lastNonWhitespaceIndex('abc'), 2);
      expect(strings.lastNonWhitespaceIndex('abc\t'), 2);
      expect(strings.lastNonWhitespaceIndex('abc '), 2);
      expect(strings.lastNonWhitespaceIndex('abc  \t \t '), 2);
      expect(strings.lastNonWhitespaceIndex('abc  \t \t abc \t \t '), 11);
      expect(strings.lastNonWhitespaceIndex('abc  \t \t abc \t \t ', 8), 2);
      expect(strings.lastNonWhitespaceIndex('  \t \t '), -1);
    });

    test('containsRtl, not in upstream: next to characters that count', () {
      for (final text in [
        ...['\u05be', 'a\u05be', '\u08c9', '\u200f', '\ufb1d', '\ufefc'],
        ...['\u{10800}', '\u{10c00}', '\u{1e800}', 'a\u{1ee00}b'],
      ]) {
        expect(strings.containsRtl(text), true, reason: text);
      }
      for (final text in [
        ...['\u05bd', '\u05bf', '\u08ca', '\u200e', '\ufb1c', '\ufefd'],
        ...['Tiếng Việt', '漢字', '\ud802', '\ud83b', '\udc00', '\uffff'],
      ]) {
        expect(strings.containsRtl(text), false, reason: text);
      }
    });

    test('containsUnusualLineTerminators, not in upstream', () {
      for (final text in ['\u2028', 'a\u2029b']) {
        expect(strings.containsUnusualLineTerminators(text), true);
      }
      for (final text in ['', 'a\r\n', '\u0085', '\u2027', '\u202a', 'ộ']) {
        expect(strings.containsUnusualLineTerminators(text), false);
      }
    });

    test('containsRTL', () {
      expect(strings.containsRtl('a'), false);
      expect(strings.containsRtl(''), false);
      expect(strings.containsRtl('${strings.utf8BomCharacter}a'), false);
      expect(strings.containsRtl('hello world!'), false);
      expect(strings.containsRtl('a📚📚b'), false);
      expect(strings.containsRtl('هناك حقيقة مثبتة منذ زمن طويل'), true);
      expect(strings.containsRtl('זוהי עובדה מבוססת שדעתו'), true);
    });

    test('issue #115221: isEmojiImprecise misses ⭐', () {
      final codePoint = strings.getNextCodePoint('⭐', '⭐'.length, 0);
      expect(strings.isEmojiImprecise(codePoint), true);
    });

    /// The first and the last code point of each range that has [property].
    List<(int, int)> rangesOf(bool Function(int codePoint) property) {
      final ranges = <(int, int)>[];
      int? start;
      for (var codePoint = 0; codePoint <= 0x110000; codePoint++) {
        final isInside = codePoint < 0x110000 && property(codePoint);
        if (isInside) {
          start ??= codePoint;
        } else if (start != null) {
          ranges.add((start, codePoint - 1));
          start = null;
        }
      }
      return ranges;
    }

    // An edge that is off by one is wrong for a single character, which the
    // comparison with upstream finds late.
    test('isEmojiImprecise, not in upstream: every code point', () {
      expect(rangesOf(strings.isEmojiImprecise), [
        (8986, 8987),
        (9200, 9200),
        (9203, 9203),
        (9728, 10175),
        (11088, 11088),
        (11093, 11093),
        (0x1f1e6, 0x1f1ff),
        (127744, 128591),
        (128640, 128764),
        (128992, 129008),
        (129280, 129535),
        (129648, 129782),
      ]);
    });

    test('isFullWidthCharacter, not in upstream: every code point', () {
      expect(rangesOf(strings.isFullWidthCharacter), [
        (0x2e80, 0xd7af),
        (0xf900, 0xfaff),
        (0xff01, 0xff5e),
        (0xffe0, 0xffe6),
      ]);
    });

    test('isFullWidthCharacter', () {
      // Fullwidth ASCII (FF01-FF5E)
      expect(
        strings.isFullWidthCharacter('Ａ'.codeUnitAt(0)),
        true,
        reason: 'Ａ U+FF21 fullwidth A',
      );
      expect(
        strings.isFullWidthCharacter('？'.codeUnitAt(0)),
        true,
        reason: '？ U+FF1F fullwidth question mark',
      );
      expect(
        strings.isFullWidthCharacter('＃'.codeUnitAt(0)),
        true,
        reason: '＃ U+FF03 fullwidth number sign',
      );
      expect(
        strings.isFullWidthCharacter('＝'.codeUnitAt(0)),
        true,
        reason: '＝ U+FF1D fullwidth equals sign',
      );

      // Hiragana (3040-309F)
      expect(
        strings.isFullWidthCharacter('あ'.codeUnitAt(0)),
        true,
        reason: 'あ U+3042 hiragana',
      );

      // Fullwidth symbols (FFE0-FFE6)
      expect(
        strings.isFullWidthCharacter('￥'.codeUnitAt(0)),
        true,
        reason: '￥ U+FFE5 fullwidth yen sign',
      );

      // Regular ASCII should not be full width
      expect(
        strings.isFullWidthCharacter('A'.codeUnitAt(0)),
        false,
        reason: 'A regular ASCII',
      );
      expect(
        strings.isFullWidthCharacter('?'.codeUnitAt(0)),
        false,
        reason: '? regular ASCII',
      );
    });

    test('isBasicASCII', () {
      void assertIsBasicAscii(String str, bool expected) {
        expect(
          strings.isBasicAscii(str),
          expected,
          reason: '$str (${str.codeUnitAt(0)})',
        );
      }

      assertIsBasicAscii('abcdefghijklmnopqrstuvwxyz', true);
      assertIsBasicAscii('ABCDEFGHIJKLMNOPQRSTUVWXYZ', true);
      assertIsBasicAscii('1234567890', true);
      assertIsBasicAscii('`~!@#\$%^&*()-_=+[{]}\\|;:\'",<.>/?', true);
      assertIsBasicAscii(' ', true);
      assertIsBasicAscii('\t', true);
      assertIsBasicAscii('\n', true);
      assertIsBasicAscii('\r', true);

      var all = '\r\t\n';
      for (var i = 32; i < 127; i++) {
        all += String.fromCharCode(i);
      }
      assertIsBasicAscii(all, true);

      assertIsBasicAscii(String.fromCharCode(31), false);
      assertIsBasicAscii(String.fromCharCode(127), false);
      assertIsBasicAscii('ü', false);
      assertIsBasicAscii('a📚📚b', false);
    });

    test('createRegExp', () {
      // Upstream also checks the flag `global`, which Dart does not have.

      // Empty
      expect(
        () => strings.createRegExp('', isRegex: false),
        throwsArgumentError,
      );

      // Escapes appropriately
      expect(strings.createRegExp('abc', isRegex: false).pattern, 'abc');
      expect(
        strings.createRegExp('([^ ,.]*)', isRegex: false).pattern,
        '\\(\\[\\^ ,\\.\\]\\*\\)',
      );
      expect(
        strings.createRegExp('([^ ,.]*)', isRegex: true).pattern,
        '([^ ,.]*)',
      );

      // Whole word
      expect(
        strings.createRegExp('abc', isRegex: false, wholeWord: true).pattern,
        '\\babc\\b',
      );
      expect(
        strings.createRegExp('abc', isRegex: true, wholeWord: true).pattern,
        '\\babc\\b',
      );
      expect(
        strings.createRegExp(' abc', isRegex: true, wholeWord: true).pattern,
        ' abc\\b',
      );
      expect(
        strings.createRegExp('abc ', isRegex: true, wholeWord: true).pattern,
        '\\babc ',
      );
      expect(
        strings.createRegExp(' abc ', isRegex: true, wholeWord: true).pattern,
        ' abc ',
      );

      final regExpWithoutFlags = strings.createRegExp('abc', isRegex: true);
      expect(regExpWithoutFlags.isCaseSensitive, false);
      expect(regExpWithoutFlags.isMultiLine, false);

      final regExpWithFlags = strings.createRegExp(
        'abc',
        isRegex: true,
        matchCase: true,
        multiline: true,
      );
      expect(regExpWithFlags.isCaseSensitive, true);
      expect(regExpWithFlags.isMultiLine, true);
    });

    test('getLeadingWhitespace', () {
      expect(strings.getLeadingWhitespace('  foo'), '  ');
      expect(strings.getLeadingWhitespace('  foo', 2), '');
      expect(strings.getLeadingWhitespace('  foo', 1, 1), '');
      expect(strings.getLeadingWhitespace('  foo', 0, 1), ' ');
      expect(strings.getLeadingWhitespace('  '), '  ');
      expect(strings.getLeadingWhitespace('  ', 1), ' ');
      expect(strings.getLeadingWhitespace('  ', 0, 1), ' ');
      expect(strings.getLeadingWhitespace('\t\tfunction foo(){', 0, 1), '\t');
      expect(strings.getLeadingWhitespace('\t\tfunction foo(){', 0, 2), '\t\t');
    });

    test('startsWithUTF8BOM', () {
      expect(strings.startsWithUtf8Bom(strings.utf8BomCharacter), true);
      expect(strings.startsWithUtf8Bom('${strings.utf8BomCharacter}a'), true);
      expect(
        strings.startsWithUtf8Bom('${strings.utf8BomCharacter}aaaaaaaaaa'),
        true,
      );
      expect(strings.startsWithUtf8Bom(' ${strings.utf8BomCharacter}'), false);
      expect(strings.startsWithUtf8Bom('foo'), false);
      expect(strings.startsWithUtf8Bom(''), false);
    });

    test('containsUppercaseCharacter', () {
      // Upstream also passes null, which is no String here.
      const cases = [
        ('', false),
        ('foo', false),
        ('föö', false),
        ('ناك', false),
        ('מבוססת', false),
        ('😀', false),
        ('(#@()*&%()@*#&09827340982374}{:">?></\'\\~`', false),
        ('Foo', true),
        ('FOO', true),
        ('FöÖ', true),
        ('FöÖ', true),
        ('\\Foo', true),
      ];
      for (final (str, result) in cases) {
        expect(
          strings.containsUppercaseCharacter(str),
          result,
          reason: 'Wrong result for $str',
        );
      }
    });

    test('containsUppercaseCharacter (ignoreEscapedChars)', () {
      const cases = [
        ('\\Woo', false),
        ('f\\S\\S', false),
        ('foo', false),
        ('Foo', true),
      ];
      for (final (str, result) in cases) {
        expect(
          strings.containsUppercaseCharacter(str, ignoreEscapedChars: true),
          result,
          reason: 'Wrong result for $str',
        );
      }
    });

    test('getGraphemeBreakType', () {
      expect(
        strings.getGraphemeBreakType(0xBC1),
        strings.GraphemeBreakType.spacingMark,
      );
    });

    test('containsAmbiguousCharacter', () {
      expect(
        strings.AmbiguousCharacters.forLocales({})
            .containsAmbiguousCharacter('abcd'),
        false,
      );
      expect(
        strings.AmbiguousCharacters.forLocales({})
            .containsAmbiguousCharacter('üå'),
        false,
      );
      expect(
        strings.AmbiguousCharacters.forLocales({})
            .containsAmbiguousCharacter('(*&^)'),
        false,
      );

      expect(
        strings.AmbiguousCharacters.forLocales({})
            .containsAmbiguousCharacter('ο'),
        true,
      );
      expect(
        strings.AmbiguousCharacters.forLocales({})
            .containsAmbiguousCharacter('abɡc'),
        true,
      );
    });

    test('containsInvisibleCharacter', () {
      expect(strings.containsInvisibleCharacter('abcd'), false);
      expect(strings.containsInvisibleCharacter(' '), true);
      expect(strings.containsInvisibleCharacter('a\u{e004e}b'), true);
      expect(strings.containsInvisibleCharacter('a\u{e015a}\u000bb'), true);
    });
  });

  test('htmlAttributeEncodeValue', () {
    expect(strings.htmlAttributeEncodeValue(''), '');
    expect(strings.htmlAttributeEncodeValue('abc'), 'abc');
    expect(
      strings.htmlAttributeEncodeValue('<script>alert("Hello")</script>'),
      '&lt;script&gt;alert(&quot;Hello&quot;)&lt;/script&gt;',
    );
    expect(
      strings.htmlAttributeEncodeValue('Hello & World'),
      'Hello &amp; World',
    );
    expect(strings.htmlAttributeEncodeValue('"Hello"'), '&quot;Hello&quot;');
    expect(strings.htmlAttributeEncodeValue('\'Hello\''), '&apos;Hello&apos;');
    expect(
      strings.htmlAttributeEncodeValue('<>&\'"'),
      '&lt;&gt;&amp;&apos;&quot;',
    );
  });

  group('not in upstream', () {
    test('createRegExp is in unicode mode only when asked', () {
      expect(strings.createRegExp('.', isRegex: true).isUnicode, false);
      expect(
        strings.createRegExp('.', isRegex: true, unicode: true).isUnicode,
        true,
      );
    });

    test('format takes indexes of more than one digit', () {
      final args = [for (var i = 0; i < 11; i++) 'arg$i'];
      expect(strings.format('{10} {01}', args), 'arg10 arg1');
      const tooLarge = '{99999999999999999999999}';
      expect(strings.format(tooLarge, args), tooLarge);
    });

    test('the invisible code points cannot be changed', () {
      expect(
        () => strings.invisibleCodePoints.add(0x61),
        throwsUnsupportedError,
      );
    });

    test('the end of a line counts as a character of length 1', () {
      expect(strings.getCharContainingOffset('ab', 2), (
        startOffset: 2,
        endOffset: 3,
      ));
    });

    test('a leading consonant joins the end of the line, as in upstream', () {
      expect(strings.nextCharLength('\u1100', 0), 1);
      expect(strings.prevCharLength('\u1100', 2), 2);
    });

    test('an iterator begins at the first character', () {
      expect(strings.CodePointIterator('ab').nextCodePoint(), 0x61);
    });

    test('trims the characters that trim of JavaScript removes', () {
      expect(
        [
          for (var charCode = 0; charCode < 0x10000; charCode++)
            if (strings.isTrimmed(charCode)) charCode,
        ],
        [
          ...[0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x20, 0xA0, 0x1680],
          for (var charCode = 0x2000; charCode <= 0x200A; charCode++) charCode,
          ...[0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF],
        ],
      );
    });
  });
}
