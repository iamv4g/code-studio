import 'package:donaco/src/editor/contrib/suggest/browser/words_in_line.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  test('the words of a line, without numbers', () {
    expect(
      wordsIn(
        'a 1 0x1F b1 1e3 -2.5 c',
        RegExp(r'[^\s]+'),
      ).map((it) => '${it.start}${it.word}'),
      ['0a', '9b1', '21c'],
    );
    // It would go on forever, or find nothing but empty words.
    expect(wordsIn('ab', RegExp('x*')), isEmpty);
  });
}
