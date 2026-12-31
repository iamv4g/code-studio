// Upstream: src/vs/editor/contrib/lineSelection/test/browser/lineSelection.test.ts
import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';

void main() {
  test('', () {
    const line1 = '    \tMy First Line\t ';
    const line2 = '\tMy Second Line';
    const line3 = '    Third Line🐶';
    const line4 = '';
    const line5 = '1';
    const text = '$line1\r\n$line2\n$line3\n$line4\r\n$line5';

    withTestCodeEditor(text, (editor) {
      void expectExpanded(Selection expected) {
        LineSelectionCommands.expandLineSelection.execute(editor);
        expect(editor.selection, expected);
      }

      for (final column in [1, 2, 5, 19, 20, 21]) {
        editor.position = Position(1, column);
        expectExpanded(const Selection(1, 1, 2, 1));
      }
      expectExpanded(const Selection(1, 1, 3, 1));
      expectExpanded(const Selection(1, 1, 4, 1));
      expectExpanded(const Selection(1, 1, 5, 1));
      expectExpanded(const Selection(1, 1, 5, line5.length + 1));
      expectExpanded(const Selection(1, 1, 5, line5.length + 1));
    });
  });
}
