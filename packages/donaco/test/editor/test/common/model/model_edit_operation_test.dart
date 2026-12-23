// Upstream: src/vs/editor/test/common/model/modelEditOperation.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../test_text_model.dart';

void main() {
  group('Editor Model - Model Edit Operation', () {
    final line1 = 'My First Line';
    final line2 = '\t\tMy Second Line';
    final line3 = '    Third Line';
    final line4 = '';
    final line5 = '1';

    late TextModel model;

    setUp(() {
      final text = '$line1\r\n$line2\n$line3\n$line4\r\n$line5';
      model = createTextModel(text);
    });

    tearDown(() {
      model.dispose();
    });

    ensureNoDisposablesAreLeakedInTestSuite();

    SingleEditOperation createSingleEditOp(
      String text,
      int positionLineNumber,
      int positionColumn, [
      int? selectionLineNumber,
      int? selectionColumn,
    ]) => SingleEditOperation(
      range: Range(
        selectionLineNumber ?? positionLineNumber,
        selectionColumn ?? positionColumn,
        positionLineNumber,
        positionColumn,
      ),
      text: text,
    );

    void assertSingleEditOp(
      SingleEditOperation singleEditOp,
      List<String> editedLines,
    ) {
      final inverse = model.applyEdits([singleEditOp], computeUndoEdits: true)!;
      expect(model.getLinesContent(), editedLines);

      final original = model.applyEdits([
        for (final edit in inverse)
          SingleEditOperation(range: edit.range, text: edit.text),
      ], computeUndoEdits: true)!;
      expect(model.getLinesContent(), [line1, line2, line3, line4, line5]);
      expect(
        [for (final edit in original) (edit.range, edit.text)],
        [(singleEditOp.range, singleEditOp.text)],
      );
    }

    test('Insert inline', () {
      assertSingleEditOp(createSingleEditOp('a', 1, 1), [
        'aMy First Line',
        line2,
        line3,
        line4,
        line5,
      ]);
    });

    test('Replace inline/inline 1', () {
      assertSingleEditOp(createSingleEditOp(' incredibly awesome', 1, 3), [
        'My incredibly awesome First Line',
        line2,
        line3,
        line4,
        line5,
      ]);
    });

    test('Replace inline/inline 2', () {
      assertSingleEditOp(createSingleEditOp(' with text at the end.', 1, 14), [
        'My First Line with text at the end.',
        line2,
        line3,
        line4,
        line5,
      ]);
    });

    test('Replace inline/inline 3', () {
      assertSingleEditOp(createSingleEditOp('My First Line.', 1, 1, 1, 14), [
        'My First Line.',
        line2,
        line3,
        line4,
        line5,
      ]);
    });

    test('Replace inline/multi line 1', () {
      assertSingleEditOp(createSingleEditOp('My First Line.', 1, 1, 3, 15), [
        'My First Line.',
        line4,
        line5,
      ]);
    });

    test('Replace inline/multi line 2', () {
      assertSingleEditOp(createSingleEditOp('My First Line.', 1, 2, 3, 15), [
        'MMy First Line.',
        line4,
        line5,
      ]);
    });

    test('Replace inline/multi line 3', () {
      assertSingleEditOp(createSingleEditOp('My First Line.', 1, 2, 3, 2), [
        'MMy First Line.   Third Line',
        line4,
        line5,
      ]);
    });

    test('Replace muli line/multi line', () {
      assertSingleEditOp(createSingleEditOp('1\n2\n3\n4\n', 1, 1), [
        '1',
        '2',
        '3',
        '4',
        line1,
        line2,
        line3,
        line4,
        line5,
      ]);
    });
  });
}
