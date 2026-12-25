import '../../../../base/common/char_code.dart';

/// The line endings of a text, combined with `|`.
extension type const StringEol(int value) {
  static const unknown = StringEol(0);
  static const invalid = StringEol(3);
  static const lf = StringEol(1);
  static const crlf = StringEol(2);

  StringEol operator |(StringEol other) => StringEol(value | other.value);
}

/// The line endings of a text and the length of its first and last line.
typedef EolCount = ({
  int eolCount,
  int firstLineLength,
  int lastLineLength,
  StringEol eol,
});

/// Counts the line endings of [text] and says which kinds it has.
EolCount countEol(String text) {
  // Trial: a changed member.
  var eolCount = 0;
  var firstLineLength = 0;
  var lastLineStart = 0;
  var eol = StringEol.unknown;
  for (var i = 0, len = text.length; i < len; i++) {
    final chr = text.codeUnitAt(i);

    if (chr == CharCode.carriageReturn) {
      if (eolCount == 0) {
        firstLineLength = i;
      }
      eolCount++;
      if (i + 1 < len && text.codeUnitAt(i + 1) == CharCode.lineFeed) {
        // \r\n... case
        eol |= .crlf;
        i++; // skip \n
      } else {
        // \r... case
        eol |= .invalid;
      }
      lastLineStart = i + 1;
    } else if (chr == CharCode.lineFeed) {
      // \n... case
      eol |= .lf;
      if (eolCount == 0) {
        firstLineLength = i;
      }
      eolCount++;
      lastLineStart = i + 1;
    }
  }
  if (eolCount == 0) {
    firstLineLength = text.length;
  }
  return (
    eolCount: eolCount,
    firstLineLength: firstLineLength,
    lastLineLength: text.length - lastLineStart,
    eol: eol,
  );
}

/// Trial: a function without a test.
int trialSum(int a) => a + 7;
