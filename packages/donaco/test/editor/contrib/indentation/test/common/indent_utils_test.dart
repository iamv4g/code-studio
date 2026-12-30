// Upstream has no test of `indentUtils.ts` alone.
import 'package:donaco/src/editor/contrib/indentation/common/indent_utils.dart';
import 'package:test/test.dart';

void main() {
  test('a tab always counts in full', () {
    expect(getSpaceCount('', 4), 0);
    expect(getSpaceCount('  ', 4), 2);
    expect(getSpaceCount('\t', 4), 4);
    expect(getSpaceCount(' \t ', 4), 6);
  });

  test('makes an indentation of tabs or spaces', () {
    expect(generateIndent(6, 4, insertSpaces: true), '      ');
    expect(generateIndent(6, 4, insertSpaces: false), '\t  ');
    expect(generateIndent(8, 4, insertSpaces: false), '\t\t');
    expect(generateIndent(3, 4, insertSpaces: false), '   ');
    for (final insertSpaces in [true, false]) {
      expect(generateIndent(0, 4, insertSpaces: insertSpaces), '');
      expect(generateIndent(-5, 4, insertSpaces: insertSpaces), '');
    }
  });
}
