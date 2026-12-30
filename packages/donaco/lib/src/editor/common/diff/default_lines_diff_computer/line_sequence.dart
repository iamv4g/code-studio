import 'dart:typed_data';

import '../../../../base/common/strings.dart';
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

  /// Whether the lines in [range] have more than [count] characters that are not
  /// whitespace.
  bool hasMoreThan(int count, OffsetRange range) {
    var left = count;
    for (var i = range.start; i < range.endExclusive; i++) {
      final line = _lines[i];
      for (var j = 0; j < line.length; j++) {
        if (!isTrimmed(line.codeUnitAt(j)) && left-- == 0) {
          return true;
        }
      }
    }
    return false;
  }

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
