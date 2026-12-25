import 'dart:typed_data';

import '../../core/ranges/offset_range.dart';
import 'algorithms/diff_algorithm.dart';
import 'utils.dart';

/// The lines of a text.
class LineSequence(
  /// A number for each line, without the whitespace at its ends.
  @override final Int32List elements,
  final List<String> _lines,
) implements ISequence {
  /// The less the lines around [offset] are indented, the higher.
  @override
  int getBoundaryScore(int offset) {
    final indentationBefore = offset == 0
        ? 0
        : _getIndentation(_lines[offset - 1]);
    final indentationAfter = offset == _lines.length
        ? 0
        : _getIndentation(_lines[offset]);
    return 1000 - (indentationBefore + indentationAfter);
  }

  String getText(OffsetRange range) => range.slice(_lines).join('\n');

  @override
  bool isStronglyEqual(int offset1, int offset2) =>
      _lines[offset1] == _lines[offset2];
}

int _getIndentation(String line) {
  var i = 0;
  while (i < line.length && isSpace(line.codeUnitAt(i))) {
    i++;
  }
  return i;
}
