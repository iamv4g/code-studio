import 'package:donaco/src/base/common/search.dart';
import 'package:test/test.dart';

/// Upstream's tests are in `replace_pattern_test.dart`.
void main() {
  test('leaves the replacement alone without a match', () {
    expect(buildReplaceStringWithCasePreserved(null, 'Ab'), 'Ab');
    expect(buildReplaceStringWithCasePreserved('', 'Ab'), 'Ab');
    expect(buildReplaceStringWithCasePreserved('A', ''), '');
  });

  test('a match without case counts as capitals', () {
    expect(buildReplaceStringWithCasePreserved('12', 'aB'), 'AB');
    // Not all in one case, and the first character has none.
    expect(buildReplaceStringWithCasePreserved('1aB', 'Ab'), 'Ab');
  });

  test('changes words that are joined in both ways', () {
    expect(buildReplaceStringWithCasePreserved('A-b_c', 'x-y_z'), 'X-y_z');
    expect(buildReplaceStringWithCasePreserved('A-b', 'x-y_Z'), 'X-y_z');
    expect(buildReplaceStringWithCasePreserved('A-', 'x-y'), 'X-y');
    expect(buildReplaceStringWithCasePreserved('A_b', 'x-y'), 'X-y');
  });

  test('knows letters that the VM does not', () {
    expect(buildReplaceStringWithCasePreserved('ABC', 'straße'), 'STRASSE');
    expect(buildReplaceStringWithCasePreserved('abc', 'ΟΔΟΣ'), 'οδος');
  });
}
