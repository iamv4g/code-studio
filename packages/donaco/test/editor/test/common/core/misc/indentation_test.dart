// Upstream has no test file for indentation.ts.

import 'package:donaco/src/editor/common/core/misc/indentation.dart';
import 'package:test/test.dart';

void main() {
  test('writes tabs as far as they go, then spaces', () {
    expect(normalizeIndentation('      a', 4, insertSpaces: false), '\t  a');
    expect(normalizeIndentation('  \ta', 4, insertSpaces: false), '\ta');
  });

  test('writes spaces only', () {
    expect(normalizeIndentation('  \t a', 4, insertSpaces: true), '     a');
  });

  test('leaves whitespace after the indentation alone', () {
    expect(normalizeIndentation('\ta\t b', 2, insertSpaces: true), '  a\t b');
  });

  test('a line of whitespace is all indentation', () {
    expect(normalizeIndentation('\t\t', 2, insertSpaces: true), '    ');
    expect(normalizeIndentation('', 2, insertSpaces: true), '');
  });
}
