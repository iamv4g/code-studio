import '../../../../base/common/strings.dart' as strings;
import '../cursor_columns.dart';

String _normalizeIndentationFromWhitespace(
  String str,
  int indentSize, {
  required bool insertSpaces,
}) {
  var spacesCnt = 0;
  for (var i = 0; i < str.length; i++) {
    if (str[i] == '\t') {
      spacesCnt = nextIndentTabStop(spacesCnt, indentSize);
    } else {
      spacesCnt++;
    }
  }

  if (insertSpaces) {
    return ' ' * spacesCnt;
  }
  return '\t' * (spacesCnt ~/ indentSize) + ' ' * (spacesCnt % indentSize);
}

/// Writes the whitespace at the start of [str] with as many tabs as possible,
/// or with spaces only if [insertSpaces] is set.
String normalizeIndentation(
  String str,
  int indentSize, {
  required bool insertSpaces,
}) {
  var firstNonWhitespaceIndex = strings.firstNonWhitespaceIndex(str);
  if (firstNonWhitespaceIndex == -1) {
    firstNonWhitespaceIndex = str.length;
  }
  return _normalizeIndentationFromWhitespace(
        str.substring(0, firstNonWhitespaceIndex),
        indentSize,
        insertSpaces: insertSpaces,
      ) +
      str.substring(firstNonWhitespaceIndex);
}
