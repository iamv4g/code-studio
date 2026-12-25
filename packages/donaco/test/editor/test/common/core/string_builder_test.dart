// Upstream: src/vs/editor/test/common/core/stringBuilder.test.ts

import 'dart:typed_data';

import 'package:donaco/src/editor/common/core/string_builder.dart';
import 'package:test/test.dart';

ByteData _encode(String text) {
  final data = ByteData(2 * text.length);
  for (var i = 0; i < text.length; i++) {
    data.setUint16(2 * i, text.codeUnitAt(i), Endian.little);
  }
  return data;
}

void main() {
  group('decodeUTF16LE', () {
    test('issue #118041: unicode character undo bug 1', () {
      expect(decodeUtf16Le(_encode('\ufeff'), 0, 1), '\ufeff');
    });

    test('issue #118041: unicode character undo bug 2', () {
      expect(decodeUtf16Le(_encode('a\ufeff'), 0, 2), 'a\ufeff');
    });

    test('issue #118041: unicode character undo bug 3', () {
      expect(decodeUtf16Le(_encode('a\ufeffb'), 0, 3), 'a\ufeffb');
    });
  });

  group('decodeUtf16Le, not in upstream:', () {
    test('texts with characters of one byte, of two and of both', () {
      for (final text in [
        '',
        'a',
        '\x00\x7f\x80\xff',
        '\u0100',
        'a\xff\u0100b',
        'Tiếng Việt',
        '😀',
        'a😀',
        '\ufeff',
        'const item = 1;\r\n' * 100,
        '${'a' * 1000}ế',
      ]) {
        // The text lies between others.
        final data = _encode('ế$text\ufeff');
        expect(decodeUtf16Le(data, 2, text.length), text);
      }
    });

    test('only a mark at the start keeps lone surrogates', () {
      expect(decodeUtf16Le(_encode('\ud83d'), 0, 1), '\ufffd');
      expect(decodeUtf16Le(_encode('\ude00'), 0, 1), '\ufffd');
      expect(decodeUtf16Le(_encode('\ud83d\ud83d\ude00'), 0, 3), '\ufffd😀');
      expect(decodeUtf16Le(_encode('a\ufeff\ud83d'), 0, 3), 'a\ufeff\ufffd');
      expect(decodeUtf16Le(_encode('a\ufffe\ud83d'), 0, 3), 'a\ufffe\ufffd');
      // What comes behind the text does not count.
      expect(decodeUtf16Le(_encode('a😀'), 0, 2), 'a\ufffd');
    });

    test(
      'a lone surrogate is replaced, unless the text starts with a mark',
      () {
        expect(decodeUtf16Le(_encode('a\ud83d'), 0, 2), 'a\ufffd');
        expect(decodeUtf16Le(_encode('\ude00😀'), 0, 3), '\ufffd😀');
        expect(decodeUtf16Le(_encode('\ufeff\ud83d'), 0, 2), '\ufeff\ud83d');
        expect(decodeUtf16Le(_encode('\ufffe\ud83d'), 0, 2), '\ufffe\ud83d');
      },
    );
  });
}
