// Upstream: src/vs/editor/test/common/model/bracketPairColorizer/combineTextEditInfos.test.ts

import 'package:donaco/src/editor/common/core/edits/text_edit.dart';
import 'package:donaco/src/editor/common/core/text/abstract_text.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/before_edit_position_mapper.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/combine_text_edit_infos.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../core/random.dart';

void main() {
  group('combineTextEditInfos', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    for (var seed = 0; seed < 50; seed++) {
      test('test$seed', () => runTest(seed));
    }
  });

  group('combineTextEditInfos, more', () {
    TextEditInfo edit(int start, int end, int length) =>
        TextEditInfo(.new(0, start), .new(0, end), .new(0, length));

    test('without edits on one side', () {
      final edits = [edit(1, 2, 3)];
      expect(combineTextEditInfos([], edits), same(edits));
      expect(combineTextEditInfos(edits, []), same(edits));
    });

    void check(
      List<TextEditInfo> first,
      List<TextEditInfo> second,
      List<TextEditInfo> expected,
    ) => expect(
      combineTextEditInfos(first, second).map((edit) => '$edit'),
      expected.map((edit) => '$edit'),
    );

    test('edits apart from each other', () {
      check([edit(5, 6, 3)], [edit(1, 2, 0)], [edit(1, 2, 0), edit(5, 6, 3)]);
      check([edit(1, 2, 3)], [edit(8, 9, 0)], [edit(1, 2, 3), edit(6, 7, 0)]);
    });

    test('an edit in the new text of another', () {
      check([edit(1, 2, 6)], [edit(3, 4, 0)], [edit(1, 2, 5)]);
    });

    test('an edit over others', () {
      check([edit(1, 2, 3), edit(4, 5, 0)], [edit(0, 9, 1)], [edit(0, 8, 1)]);
    });

    test('an edit after the last one of the first', () {
      check([edit(1, 1, 1)], [edit(3, 5, 2)], [edit(1, 1, 1), edit(2, 4, 2)]);
    });
  });
}

/// Upstream uses a text model, of which it only needs the text.
void runTest(int seed) {
  final rng = Random(seed);

  final textS0 = StringText('abcde\nfghij\nklmno\npqrst\n');

  final edits1 = getRandomEditInfos(textS0, rng.nextIntRange(1, 4), rng);
  final textS1 = StringText(toEdit(edits1).apply(textS0));

  final edits2 = getRandomEditInfos(textS1, rng.nextIntRange(1, 4), rng);
  var textS2 = StringText(toEdit(edits2).apply(textS1));

  final combinedEdits = combineTextEditInfos(edits1, edits2);
  for (final edit in combinedEdits) {
    final range = edit.startOffset.toRange(
      edit.startOffset.add(edit.newLength),
    );
    final value = textS2.getValueOfRange(range);
    expect(value, matches(RegExp(r'^(L|C|\n)*$')), reason: 'Invalid edit');
    textS2 = StringText(
      TextEdit([
        TextReplacement(
          range,
          textS0.getValueOfRange(edit.startOffset.toRange(edit.endOffset)),
        ),
      ]).apply(textS2),
    );
  }

  expect(textS2.value, textS0.value);
}

List<TextEditInfo> getRandomEditInfos(
  StringText text,
  int count,
  Random rng, {
  bool disjoint = false,
}) {
  final edits = <TextEditInfo>[];
  var i = 0;
  for (var j = 0; j < count; j++) {
    edits.add(_getRandomEdit(text, i, rng));
    i =
        text.transformer.getOffset(edits[j].endOffset.toPosition()) +
        (disjoint ? 1 : 0);
  }
  return edits;
}

TextEditInfo _getRandomEdit(StringText text, int rangeOffsetStart, Random rng) {
  final length = text.value.length;
  final offsetStart = rng.nextIntRange(rangeOffsetStart, length);
  final offsetEnd = rng.nextIntRange(offsetStart, length);

  final lineCount = rng.nextIntRange(0, 3);
  final columnCount = rng.nextIntRange(0, 5);

  return TextEditInfo(
    .fromPosition(text.transformer.getPosition(offsetStart)),
    .fromPosition(text.transformer.getPosition(offsetEnd)),
    .new(lineCount, columnCount),
  );
}

TextEdit toEdit(List<TextEditInfo> edits) => TextEdit([
  for (final TextEditInfo(:startOffset, :endOffset, :newLength) in edits)
    TextReplacement(
      startOffset.toRange(endOffset),
      'LLL\n' * newLength.lineCount + 'C' * newLength.columnCount,
    ),
]);
