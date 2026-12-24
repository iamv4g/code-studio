import '../../../base/common/char_code.dart';

/// Returns:
///  - -1 => the line consists of whitespace
///  - otherwise => the indent level is returned value
int computeIndentLevel(String line, int tabSize) {
  var indent = 0;
  // A loop over `codeUnits` takes much longer on the web.
  for (var i = 0; i < line.length; i++) {
    switch (line.codeUnitAt(i)) {
      case CharCode.space:
        indent++;
      case CharCode.tab:
        indent += tabSize - indent % tabSize;
      default:
        return indent;
    }
  }
  return -1; // line only consists of whitespace
}
