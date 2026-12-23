// Upstream has no test file for textModelDefaults.ts.

import 'package:donaco/src/editor/common/core/misc/text_model_defaults.dart';
import 'package:test/test.dart';

void main() {
  test('has the values of upstream', () {
    expect(kEditorModelDefaults, (
      tabSize: 4,
      indentSize: 4,
      insertSpaces: true,
      detectIndentation: true,
      trimAutoWhitespace: true,
      largeFileOptimizations: true,
      bracketPairColorizationOptions: (
        enabled: true,
        independentColorPoolPerBracketType: false,
      ),
    ));
  });
}
