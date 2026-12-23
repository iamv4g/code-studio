// Upstream: src/vs/editor/test/common/core/textLength.test.ts

import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

void main() {
  group('TextLength', () {
    test('ofText counts UTF-16 code units', () {
      expect(
        [
          TextLength.ofText(''),
          TextLength.ofText('abc'),
          TextLength.ofText('😀'),
          TextLength.ofText('a😀𝄞b'),
          TextLength.ofText('e\u0301'),
          TextLength.ofText('\ud83d'),
          TextLength.ofText('\ude00'),
        ],
        const [
          TextLength(0, 0),
          TextLength(0, 3),
          TextLength(0, 2),
          TextLength(0, 6),
          TextLength(0, 2),
          TextLength(0, 1),
          TextLength(0, 1),
        ],
      );
    });

    test('ofText counts UTF-16 columns after the last newline', () {
      expect(
        [
          TextLength.ofText('😀\nx'),
          TextLength.ofText('x\n😀𝄞'),
          TextLength.ofText('😀\n𝄞\n'),
        ],
        const [TextLength(1, 1), TextLength(1, 4), TextLength(2, 0)],
      );
    });
  });

  group('TextLength, not in upstream:', () {
    test('a carriage return counts as a column', () {
      expect(TextLength.ofText('a\r\nb'), const TextLength(1, 1));
      expect(TextLength.ofText('a\rb'), const TextLength(0, 3));
      expect(TextLength.ofText('a\r'), const TextLength(0, 2));
    });

    test('is a value', () {
      final length = TextLength.ofText('a\nbc');
      expect(length, const TextLength(1, 2));
      expect(length.hashCode, const TextLength(1, 2).hashCode);
      expect(length, isNot(const TextLength(1, 3)));
      expect(length, isNot(const TextLength(2, 2)));
    });

    test('sum of nothing is zero', () {
      expect(TextLength.sum(<String>[], TextLength.ofText), TextLength.zero);
      expect(
        TextLength.sum(['ab', 'c\nd', 'e'], TextLength.ofText),
        TextLength.ofText('abc\nde'),
      );
    });
  });
}
