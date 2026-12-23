// Upstream has no test file for eolCounter.ts.

import 'package:donaco/src/editor/common/core/misc/eol_counter.dart';
import 'package:test/test.dart';

void main() {
  test('text without a line ending', () {
    expect(countEOL(''), (
      eolCount: 0,
      firstLineLength: 0,
      lastLineLength: 0,
      eol: StringEOL.unknown,
    ));
    expect(countEOL('abc'), (
      eolCount: 0,
      firstLineLength: 3,
      lastLineLength: 3,
      eol: StringEOL.unknown,
    ));
  });

  test('each kind of line ending', () {
    expect(countEOL('ab\ncde'), (
      eolCount: 1,
      firstLineLength: 2,
      lastLineLength: 3,
      eol: StringEOL.lf,
    ));
    expect(countEOL('ab\r\ncde'), (
      eolCount: 1,
      firstLineLength: 2,
      lastLineLength: 3,
      eol: StringEOL.crlf,
    ));
    expect(countEOL('ab\rcde'), (
      eolCount: 1,
      firstLineLength: 2,
      lastLineLength: 3,
      eol: StringEOL.invalid,
    ));
  });

  test('a carriage return at the end', () {
    expect(countEOL('ab\r'), (
      eolCount: 1,
      firstLineLength: 2,
      lastLineLength: 0,
      eol: StringEOL.invalid,
    ));
  });

  test('LF and CRLF together are invalid', () {
    expect(countEOL('a\nb\r\n'), (
      eolCount: 2,
      firstLineLength: 1,
      lastLineLength: 0,
      eol: StringEOL.invalid,
    ));
  });

  test('a CRLF at the end is one line ending', () {
    expect(countEOL('a\r\n'), (
      eolCount: 1,
      firstLineLength: 1,
      lastLineLength: 0,
      eol: StringEOL.crlf,
    ));
  });

  test('a later LF keeps the first line and the earlier kinds', () {
    expect(countEOL('a\r\nbc\n'), (
      eolCount: 2,
      firstLineLength: 1,
      lastLineLength: 0,
      eol: StringEOL.invalid,
    ));
  });
}
