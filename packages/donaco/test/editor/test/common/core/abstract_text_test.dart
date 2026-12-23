import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/editor/common/core/position.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/core/ranges/line_range.dart';
import 'package:donaco/src/editor/common/core/text/abstract_text.dart';
import 'package:donaco/src/editor/common/core/text/text_length.dart';
import 'package:test/test.dart';

void main() {
  group('AbstractText, not in upstream:', () {
    test('ArrayText and StringText read the same', () {
      for (final AbstractText text in [
        ArrayText(['abc', '', 'de']),
        StringText('abc\n\nde'),
      ]) {
        expect(text.value, 'abc\n\nde');
        expect(text.length, const TextLength(2, 2));
        expect(text.endPositionExclusive, const Position(3, 3));
        expect(text.lineRange, LineRange(1, 4));
        expect(text.getValueOfRange(const Range(1, 2, 3, 2)), 'bc\n\nd');
        expect(text.getValueOfRange(const Range(1, 2, 1, 3)), 'b');
        expect(text.getLineAt(3), 'de');
        expect(text.getLineLength(1), 3);
        expect(text.lines, ['abc', '', 'de']);
        expect(text.getLinesOfRange(LineRange(2, 4)), ['', 'de']);
      }
    });

    test('a text needs one line at least', () {
      expect(() => ArrayText([]), throwsA(isA<BugIndicatingError>()));
      expect(ArrayText(['']).value, '');
    });

    test('equals compares the values', () {
      final text = StringText('a\nb');
      expect(text.equals(text), true);
      expect(text.equals(ArrayText(['a', 'b'])), true);
      expect(text.equals(StringText('a')), false);
    });
  });
}
