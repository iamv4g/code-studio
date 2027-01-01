// Upstream: src/vs/editor/contrib/folding/test/browser/indentFold.test.ts
import 'package:donaco/src/editor/contrib/folding/browser/indent_range_provider.dart';
import 'package:donaco/src/editor/contrib/folding/browser/region_provider.dart';
import 'package:test/test.dart';

import '../../../../test/common/test_text_model.dart';

void main() {
  test('Limit by indent', () {
    const lines = [
      /* 1*/ 'A',
      /* 2*/ '  A',
      /* 3*/ '  A',
      /* 4*/ '    A',
      /* 5*/ '      A',
      /* 6*/ '    A',
      /* 7*/ '      A',
      /* 8*/ '      A',
      /* 9*/ '         A',
      /* 10*/ '      A',
      /* 11*/ '         A',
      /* 12*/ '  A',
      /* 13*/ '              A',
      /* 14*/ '                 A',
      /* 15*/ 'A',
      /* 16*/ '  A',
    ];
    const r1 = (start: 1, end: 14); //0
    const r2 = (start: 3, end: 11); //1
    const r3 = (start: 4, end: 5); //2
    const r4 = (start: 6, end: 11); //2
    const r5 = (start: 8, end: 9); //3
    const r6 = (start: 10, end: 11); //3
    const r7 = (start: 12, end: 14); //1
    const r8 = (start: 13, end: 14); //4
    const r9 = (start: 15, end: 16); //0

    final model = createTextModel(lines.join('\n'));

    void assertLimit(
      int maxEntries,
      List<({int start, int end})> expectedRanges,
      String message,
    ) {
      final limit = FoldingLimit(() => maxEntries);
      final indentRanges = computeRanges(model, offSide: true, limit: limit);
      expect(
        indentRanges.length,
        lessThanOrEqualTo(maxEntries),
        reason: 'max $message',
      );
      expect(
        [
          for (var i = 0; i < indentRanges.length; i++)
            (
              start: indentRanges.getStartLineNumber(i),
              end: indentRanges.getEndLineNumber(i),
            ),
        ],
        expectedRanges,
        reason: message,
      );
      expect(
        limit.limited,
        9 <= maxEntries ? null : maxEntries,
        reason: 'limited',
      );
      expect(limit.computed, 9);
    }

    assertLimit(1000, [r1, r2, r3, r4, r5, r6, r7, r8, r9], '1000');
    assertLimit(9, [r1, r2, r3, r4, r5, r6, r7, r8, r9], '9');
    assertLimit(8, [r1, r2, r3, r4, r5, r6, r7, r9], '8');
    assertLimit(7, [r1, r2, r3, r4, r5, r7, r9], '7');
    assertLimit(6, [r1, r2, r3, r4, r7, r9], '6');
    assertLimit(5, [r1, r2, r3, r7, r9], '5');
    assertLimit(4, [r1, r2, r7, r9], '4');
    assertLimit(3, [r1, r2, r9], '3');
    assertLimit(2, [r1, r9], '2');
    assertLimit(1, [r1], '1');
    assertLimit(0, [], '0');

    model.dispose();
  });
}
