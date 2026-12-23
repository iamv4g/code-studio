import 'package:donaco/src/editor/common/model/utils.dart';
import 'package:test/test.dart';

void main() {
  test('computeIndentLevel, not in upstream', () {
    for (final (line, tabSize, expected) in const [
      ('', 4, -1),
      (' \t ', 4, -1),
      ('a', 4, 0),
      ('  a', 4, 2),
      ('\ta', 4, 4),
      ('  \ta', 4, 4),
      ('    \ta', 4, 8),
      ('  \t a', 3, 4),
    ]) {
      expect(computeIndentLevel(line, tabSize), expected, reason: '"$line"');
    }
  });
}
