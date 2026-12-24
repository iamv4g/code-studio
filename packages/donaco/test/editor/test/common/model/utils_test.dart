import 'package:donaco/src/editor/common/model/utils.dart';
import 'package:test/test.dart';

void main() {
  // The one test of upstream for this file is in model_line_test.dart.
  test('computeIndentLevel, not in upstream', () {
    for (final (line, tabSize, expected) in const [
      (' \t ', 4, -1),
      ('  \t a', 3, 4),
      ('\t\ta', 1, 2),
    ]) {
      expect(computeIndentLevel(line, tabSize), expected, reason: '"$line"');
    }
  });
}
