// Upstream: src/vs/editor/test/common/core/textEdit.test.ts

import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/base/common/js_number.dart';
import 'package:donaco/src/editor/common/core/edits/text_edit.dart';
import 'package:donaco/src/editor/common/core/position.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/core/ranges/offset_range.dart';
import 'package:donaco/src/editor/common/core/selection.dart';
import 'package:donaco/src/editor/common/core/text/abstract_text.dart';
import 'package:test/test.dart';

import 'random.dart';

void main() {
  group('TextEdit', () {
    group('inverse', () {
      test('insertion of a surrogate pair', () {
        final source = StringText('abc');
        final edit = TextEdit.insert(const Position(1, 2), '😀');

        expect(
          edit.inverse(source).applyToString(edit.apply(source)),
          source.value,
        );
      });

      test('multiline replacement ending in surrogate pairs', () {
        final source = StringText('abc\ndef');
        final edit = TextEdit.replace(const Range(1, 2, 2, 2), 'x\n😀𝄞');

        expect(
          edit.inverse(source).applyToString(edit.apply(source)),
          source.value,
        );
      });

      test(
        'multiple replacements containing surrogate pairs on the same line',
        () {
          final source = StringText('abcd');
          final edit = TextEdit(const [
            TextReplacement(Range(1, 2, 1, 2), '😀'),
            TextReplacement(Range(1, 3, 1, 4), '𝄞'),
          ]);

          expect(
            edit.inverse(source).applyToString(edit.apply(source)),
            source.value,
          );
        },
      );

      for (var seed = 0; seed < 20; seed++) {
        test('test $seed', () {
          final rand = Random(seed);
          final source = StringText(
            rand.nextMultiLineString(10, OffsetRange(0, 10)),
          );

          final edit = rand.nextTextEdit(source, rand.nextIntRange(1, 5));
          final invEdit = edit.inverse(source);

          final s1 = edit.apply(source);
          final s2 = invEdit.applyToString(s1);

          expect(s2, source.value);
        });
      }
    });

    group('removeCommonPrefixAndSuffix', () {
      test('preserves surrogate pairs around the changed text', () {
        final source = StringText('😀abc𝄞');
        const replacement = TextReplacement(Range(1, 1, 1, 8), '😀axc𝄞');
        final reduced = replacement.removeCommonPrefixAndSuffix(source);

        expect(reduced.range, const Range(1, 4, 1, 5));
        expect(reduced.text, 'x');
        expect(reduced.toEdit().apply(source), '😀axc𝄞');
      });
    });

    group('compose', () {
      for (var seed = 0; seed < 100; seed++) {
        test('case $seed', () {
          final rand = Random(seed);

          final s0 = StringText(
            rand.nextMultiLineString(10, OffsetRange(0, 10)),
          );

          final edits1 = rand.nextTextEdit(s0, rand.nextIntRange(1, 4));
          final s1 = edits1.applyToString(s0.value);

          final s1Text = StringText(s1);
          final edits2 = rand.nextTextEdit(s1Text, rand.nextIntRange(1, 4));
          final s2 = edits2.applyToString(s1);

          final combinedEdits = edits1.compose(edits2);
          expect(combinedEdits.applyToString(s0.value), s2);
        });
      }
    });
  });

  group('TextEdit, not in upstream:', () {
    test('replacements at the same position keep their order', () {
      // More than 32, because the sort of the SDK keeps the order of fewer.
      final edit = TextEdit.fromParallelReplacementsUnsorted([
        for (var i = 0; i < 50; i++)
          TextReplacement(const Range(1, 1, 1, 1), '$i,'),
      ]);
      expect(
        edit.applyToString(''),
        [for (var i = 0; i < 50; i++) '$i,'].join(),
      );
    });

    test('equal edits have the same hash code', () {
      TextEdit edit(String text) =>
          TextEdit.replace(const Range(1, 2, 3, 4), text);
      expect(edit('a'), edit('a'));
      expect(edit('a').hashCode, edit('a').hashCode);
      expect(edit('a'), isNot(edit('b')));
      expect(edit('a').hashCode, isNot(edit('b').hashCode));
      expect(edit('a'), isNot(TextEdit(const [])));
    });

    test('the largest column stands for the end of a line', () {
      final edit = TextEdit.replace(const Range(1, 1, 1, kMaxSafeInteger), 'x');
      expect(edit.applyToString('ab'), 'x');
    });

    test('a selection is equal to its range in a replacement', () {
      const range = TextReplacement(Range(1, 2, 3, 4), 'a');
      const selection = TextReplacement(Selection(3, 4, 1, 2), 'a');
      expect(range, selection);
      expect(range.hashCode, selection.hashCode);
    });

    test('there is nothing to join without replacements', () {
      expect(
        () => TextEdit(const []).toReplacement(StringText('a')),
        throwsA(isA<BugIndicatingError>()),
      );
    });
  });
}
