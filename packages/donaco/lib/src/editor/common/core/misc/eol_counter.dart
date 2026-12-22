import '../../../../base/common/char_code.dart';

/// The line endings of a text, combined with `|`.
abstract final class StringEOL {
  static const int unknown = 0;
  static const int invalid = 3;
  static const int lf = 1;
  static const int crlf = 2;
}

/// Returns the number of line endings, the length of the first line, the length
/// of the last line and the [StringEOL] of [text].
(int, int, int, int) countEOL(String text) {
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
        eol |= StringEOL.crlf;
        i++; // skip \n
      } else {
        // \r... case
        eol |= StringEOL.invalid;
      }
      lastLineStart = i + 1;
    } else if (chr == CharCode.LineFeed) {
      // \n... case
      eol |= StringEOL.lf;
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
  return (eolCount, firstLineLength, text.length - lastLineStart, eol);
}
