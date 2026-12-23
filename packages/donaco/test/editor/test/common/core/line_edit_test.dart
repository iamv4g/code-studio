import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/editor/common/core/edits/line_edit.dart';
import 'package:donaco/src/editor/common/core/edits/text_edit.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/core/ranges/line_range.dart';
import 'package:donaco/src/editor/common/core/text/abstract_text.dart';
import 'package:test/test.dart';

void main() {
  group('LineEdit, not in upstream:', () {
    final lines = [for (var i = 1; i <= 12; i++) 'line $i'];
    final edit = LineEdit([
      LineReplacement(LineRange(3, 4), ['new 3', 'new 3b']),
      LineReplacement(LineRange(12, 13), []),
    ]);

    test('humanReadablePatch', () {
      expect(edit.humanReadablePatch(lines), '''
    1   1 line 1
    2   2 line 2
-   3     line 3
+       3 new 3
+       4 new 3b
    4   5 line 4
    5   6 line 5
    6   7 line 6
---
   10  11 line 10
   11  12 line 11
-  12     line 12''');
      expect(
        LineReplacement(
          LineRange(2, 3),
          [],
        ).toLineEdit().humanReadablePatch(['only']),
        '    1   1 only\n'
        '-   2     [[[[[ WARNING: LINE DOES NOT EXIST ]]]]]',
      );
    });

    test('apply and inverse', () {
      final after = edit.apply(lines);
      expect(after, [
        ...lines.take(2),
        'new 3',
        'new 3b',
        ...lines.getRange(3, 11),
      ]);
      expect(edit.inverse(lines).apply(after), lines);
    });

    test('a replacement after the last line', () {
      final edit = LineEdit([
        LineReplacement(LineRange(1, 5), ['a']),
        LineReplacement(LineRange(5, 5), ['b']),
      ]);
      expect(edit.apply(['x', 'y']), ['a', 'b']);
    });

    test('the patch of an empty list starts without a separator', () {
      final edit = LineEdit([
        LineReplacement(LineRange(1, 1), []),
        LineReplacement(LineRange(9, 9), ['a']),
      ]);
      expect(edit.humanReadablePatch([]), startsWith('---\n'));
    });

    test('a carriage return at the end of a line is not a part of it', () {
      final text = ArrayText(['ab\r', 'c']);
      final edit = LineReplacement.fromSingleTextEdit(
        const TextReplacement(Range(1, 1, 1, 2), 'X'),
        text,
      );
      expect(edit.newLines, ['Xb']);
    });

    test('fromTextEdit joins replacements that share a line', () {
      final text = StringText('ab\ncd\nef');
      final textEdit = TextEdit(const [
        TextReplacement(Range(1, 1, 1, 2), 'x'),
        TextReplacement(Range(1, 2, 2, 1), 'y'),
        TextReplacement(Range(3, 1, 3, 1), 'z'),
      ]);
      final lineEdit = LineEdit.fromTextEdit(textEdit, text);
      expect('$lineEdit', '[1,3)->["xycd"],[3,4)->["zef"]');
      expect(lineEdit.toEdit(text).apply(text.value), textEdit.apply(text));
    });

    test('createFromUnsorted keeps the order of insertions at one line', () {
      final sorted = LineEdit.createFromUnsorted([
        LineReplacement(LineRange(5, 6), ['last']),
        for (var i = 0; i < 50; i++) LineReplacement(LineRange(2, 2), ['$i']),
      ]);
      expect(
        [for (final r in sorted.replacements) ...r.newLines],
        [for (var i = 0; i < 50; i++) '$i', 'last'],
      );
    });

    test('replacements must be sorted and disjoint', () {
      expect(
        () => LineEdit([
          LineReplacement(LineRange(2, 4), []),
          LineReplacement(LineRange(3, 5), []),
        ]),
        throwsA(isA<BugIndicatingError>()),
      );
      expect(LineEdit.empty.isEmpty, true);
    });
  });
}
