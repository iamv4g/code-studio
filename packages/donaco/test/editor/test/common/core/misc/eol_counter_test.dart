// Upstream has no test file for eolCounter.ts.

import 'package:donaco/src/editor/common/core/misc/eol_counter.dart';
import 'package:test/test.dart';

void main() {
  test('text without a line ending', () {
    expect(countEOL(''), (0, 0, 0, StringEOL.unknown));
    expect(countEOL('abc'), (0, 3, 3, StringEOL.unknown));
  });

  test('each kind of line ending', () {
    expect(countEOL('ab\ncde'), (1, 2, 3, StringEOL.lf));
    expect(countEOL('ab\r\ncde'), (1, 2, 3, StringEOL.crlf));
    expect(countEOL('ab\rcde'), (1, 2, 3, StringEOL.invalid));
  });

  test('a carriage return at the end', () {
    expect(countEOL('ab\r'), (1, 2, 0, StringEOL.invalid));
  });

  test('LF and CRLF together are invalid', () {
    expect(countEOL('a\nb\r\n'), (2, 1, 0, StringEOL.invalid));
  });
}
