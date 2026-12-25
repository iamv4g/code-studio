import 'dart:math' as math;
import 'dart:typed_data';

import '../../../../base/common/char_code.dart';
import '../../core/ranges/line_range.dart';
import '../range_mapping.dart';

bool isSpace(int charCode) =>
    charCode == CharCode.space || charCode == CharCode.tab;

/// Whether `trim` of JavaScript removes [charCode]. `trim` of Dart also removes
/// U+0085.
bool isTrimmed(int charCode) => switch (charCode) {
  < 0x80 => charCode == 0x20 || charCode >= 0x09 && charCode <= 0x0D,
  0xA0 || 0x1680 || 0x2028 || 0x2029 || 0x202F || 0x205F || 0x3000 => true,
  0xFEFF => true,
  _ => charCode >= 0x2000 && charCode <= 0x200A,
};

/// [line] without the whitespace at its ends, as `trim` of JavaScript gives it.
String trimLine(String line) {
  var start = 0;
  var end = line.length;
  while (start < end && isTrimmed(line.codeUnitAt(start))) {
    start++;
  }
  while (end > start && isTrimmed(line.codeUnitAt(end - 1))) {
    end--;
  }
  return line.substring(start, end);
}

/// Some lines of a text, to be compared by how often each character occurs.
class LineRangeFragment._(
  final LineRange range,

  /// The change that has the lines.
  final DetailedLineRangeMapping source,

  /// The characters that occur, sorted, and how often each of them does.
  final Uint16List _characters,
  final Int32List _counts,

  /// The number of characters, with one line break for each line.
  final int _totalCount,
) {
  factory(
    LineRange range,
    List<String> lines,
    DetailedLineRangeMapping source,
  ) {
    final counts = {CharCode.lineFeed: range.length};
    var totalCount = range.length;
    range.forEach((lineNumber) {
      final line = lines[lineNumber - 1];
      totalCount += line.length;
      for (var i = 0; i < line.length; i++) {
        final character = line.codeUnitAt(i);
        counts[character] = (counts[character] ?? 0) + 1;
      }
    });
    final characters = Uint16List.fromList(counts.keys.toList())..sort();
    return LineRangeFragment._(
      range,
      source,
      characters,
      Int32List.fromList([
        for (final character in characters) counts[character]!,
      ]),
      totalCount,
    );
  }

  /// 1 when both have the same characters, 0 when they have none in common.
  double computeSimilarity(LineRangeFragment other) {
    var common = 0;
    var i = 0;
    var j = 0;
    while (i < _characters.length && j < other._characters.length) {
      switch ((_characters[i] - other._characters[j]).sign) {
        case 0:
          common += math.min(_counts[i++], other._counts[j++]);
        case -1:
          i++;
        default:
          j++;
      }
    }
    final total = _totalCount + other._totalCount;
    return 1 - (total - 2 * common) / total;
  }
}
