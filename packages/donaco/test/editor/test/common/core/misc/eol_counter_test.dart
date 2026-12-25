// Upstream has no test file for eolCounter.ts.

import 'package:donaco/src/editor/common/core/misc/eol_counter.dart';
import 'package:test/test.dart';

void main() {
  test('text without a line ending', () {
    expect(countEol(''), (
      eolCount: 0,
      firstLineLength: 0,
      lastLineLength: 0,
      eol: StringEol.unknown,
    ));
    expect(countEol('abc'), (
      eolCount: 0,
      firstLineLength: 3,
      lastLineLength: 3,
      eol: StringEol.unknown,
    ));
  });

  test('each kind of line ending', () {
    expect(countEol('ab\ncde'), (
      eolCount: 1,
      firstLineLength: 2,
      lastLineLength: 3,
      eol: StringEol.lf,
    ));
    expect(countEol('ab\r\ncde'), (
      eolCount: 1,
      firstLineLength: 2,
      lastLineLength: 3,
      eol: StringEol.crlf,
    ));
    expect(countEol('ab\rcde'), (
      eolCount: 1,
      firstLineLength: 2,
      lastLineLength: 3,
      eol: StringEol.invalid,
    ));
  });

  test('a carriage return at the end', () {
    expect(countEol('ab\r'), (
      eolCount: 1,
      firstLineLength: 2,
      lastLineLength: 0,
      eol: StringEol.invalid,
    ));
  });

  test('LF and CRLF together are invalid', () {
    expect(countEol('a\nb\r\n'), (
      eolCount: 2,
      firstLineLength: 1,
      lastLineLength: 0,
      eol: StringEol.invalid,
    ));
  });

  test('a CRLF at the end is one line ending', () {
    expect(countEol('a\r\n'), (
      eolCount: 1,
      firstLineLength: 1,
      lastLineLength: 0,
      eol: StringEol.crlf,
    ));
  });

  test('a later LF keeps the first line and the earlier kinds', () {
    expect(countEol('a\r\nbc\n'), (
      eolCount: 2,
      firstLineLength: 1,
      lastLineLength: 0,
      eol: StringEol.invalid,
    ));
  });

  test('trial', () => expect(trialSum(1), 8));
}
