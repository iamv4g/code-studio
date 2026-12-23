import 'package:donaco/src/editor/common/model/utils.dart';
import 'package:test/test.dart';

void main() {
  // The one test of upstream for this file. It is part of
  // src/vs/editor/test/common/model/model.line.test.ts, whose other tests need
  // the text model.
  group('ModelLine - getIndentLevel', () {
    test('getIndentLevel', () {
      for (final (text, expected) in const [
        ('', -1),
        (' ', -1),
        ('   \t', -1),
        ('Hello', 0),
        (' Hello', 1),
        ('   Hello', 3),
        ('\tHello', 4),
        (' \tHello', 4),
        ('  \tHello', 4),
        ('   \tHello', 4),
        ('    \tHello', 8),
        ('     \tHello', 8),
        ('\t Hello', 5),
        ('\t \tHello', 8),
      ]) {
        expect(computeIndentLevel(text, 4), expected, reason: '"$text"');
      }
    });
  });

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
