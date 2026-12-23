import 'package:donaco/src/base/common/html_content.dart';
import 'package:test/test.dart';

// Our own. The tests of htmlContent.test.ts and markdownString.test.ts are
// about functions that are not ported yet.
void main() {
  test('only a trusted text can name commands', () {
    const text = MarkdownString(
      'text',
      isTrusted: true,
      enabledCommands: ['a'],
    );
    expect(text.enabledCommands, ['a']);
    expect(
      () => MarkdownString('text', enabledCommands: [text.value]),
      throwsA(isA<AssertionError>()),
    );
  });
}
