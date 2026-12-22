import '../../../../base/common/char_code.dart';

/// The line endings of a text, combined with `|`.
extension type const StringEOL(int value) {
  static const unknown = StringEOL(0);
  static const invalid = StringEOL(3);
  static const lf = StringEOL(1);
  static const crlf = StringEOL(2);

  StringEOL operator |(StringEOL other) => StringEOL(value | other.value);
}

/// Counts the line endings of [text] and says which kinds it has.
({int eolCount, int firstLineLength, int lastLineLength, StringEOL eol})
countEOL(String text) {
  var eolCount = 0;
  var firstLineLength = 0;
  var lastLineStart = 0;
  var eol = StringEOL.unknown;
  for (var i = 0, len = text.length; i < len; i++) {
    final chr = text.codeUnitAt(i);

    if (chr == CharCode.CarriageReturn) {
      if (eolCount == 0) {
        firstLineLength = i;
      }
      eolCount++;
      if (i + 1 < len && text.codeUnitAt(i + 1) == CharCode.LineFeed) {
        // \r\n... case
        eol |= .crlf;
        i++; // skip \n
      } else {
        // \r... case
        eol |= .invalid;
      }
      lastLineStart = i + 1;
    } else if (chr == CharCode.LineFeed) {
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
