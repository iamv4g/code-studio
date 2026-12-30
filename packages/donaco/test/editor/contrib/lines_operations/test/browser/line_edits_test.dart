import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/lines_operations/browser/line_edits.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';

/// The commands are tested in lines_operations_test.dart and lines_commands_test.dart.
void main() {
  // An editor would move them into the text without a word.
  test('no edit and no cursor is outside of the text', () {
    withTestCodeEditor('a\na\nbc', (editor) {
      final model = editor.model;
      expect(
        deleteDuplicateLines(model, const [Selection(1, 1, 3, 2)])?.selections,
        const [Selection(1, 1, 2, 3)],
      );
      final (:edits, :selections) = deleteAllRight(model, const [
        Selection(3, 3, 3, 3),
      ]);
      expect(edits.single.range, const Range(3, 3, 3, 3));
      expect(selections, const [Selection(3, 3, 3, 3)]);
    });
  });
}
