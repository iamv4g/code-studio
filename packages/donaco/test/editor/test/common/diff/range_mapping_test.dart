import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

void main() {
  // As in upstream's defaultLinesDiffComputer.test.ts. Its other tests are about
  // units that are not ported yet.
  group('lineRangeMapping', () {
    test('Simple', () {
      expect(
        const RangeMapping(Range(2, 1, 3, 1), Range(2, 1, 2, 1))
            .toLineRangeMapping(
              ArrayText(['const abc = "helloworld".split("");', '', '']),
              ArrayText(['const asciiLower = "helloworld".split("");', '']),
            )
            .toString(),
        '{[2,3)->[2,2)}',
      );
    });

    test('Empty Lines', () {
      expect(
        const RangeMapping(Range(2, 1, 2, 1), Range(2, 1, 4, 1))
            .toLineRangeMapping(
              ArrayText(['', '']),
              ArrayText(['', '', '', '']),
            )
            .toString(),
        '{[2,2)->[2,4)}',
      );
    });
  });

  // Our own from here on. The scenario lineRangeMapping compares the rest with
  // upstream.
  test('a mapping of an empty range at the end of the text is valid', () {
    final mapping = LineRangeMapping(LineRange(3, 3), LineRange(3, 4));
    expect(
      mapping.toValidRangeMapping(['ab', 'c'], ['ab', 'c', 'def']).toString(),
      '{[2,2 -> 2,2]->[2,2 -> 3,4]}',
    );
    expect(
      mapping.toRangeMapping().toString(),
      '{[2,9007199254740991 -> 2,9007199254740991]->'
      '[2,9007199254740991 -> 3,9007199254740991]}',
    );
  });

  test('a mapping of nothing to the entire text is no diff', () {
    final mapping = LineRangeMapping(LineRange(1, 1), LineRange(1, 3));
    expect(
      () => mapping.toValidRangeMapping([''], ['a', 'b']),
      throwsA(isA<BugIndicatingError>()),
    );
  });

  test('the options have defaults', () {
    const options = LinesDiffComputerOptions(
      ignoreTrimWhitespace: true,
      computeMoves: false,
    );
    expect(options.maxComputationTime, null);
    expect(options.extendToSubwords, false);
  });
}
