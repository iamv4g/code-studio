import 'package:donaco/src/base/common/html_content.dart';
import 'package:test/test.dart';

// Our own. The tests of htmlContent.test.ts and markdownString.test.ts are
// about functions that are not ported yet.
void main() {
  test('nothing is allowed by default', () {
    const text = MarkdownString('text');
    expect(text.trust, MarkdownTrust.none);
    expect(text.supportThemeIcons, isFalse);
    expect(text.supportHtml, isFalse);
    expect(text.supportAlertSyntax, isFalse);
  });

  test('a text is trusted for no command, for all or for some', () {
    for (final (MarkdownTrust trust, isTrusted, allowed) in [
      (.none, false, <String>[]),
      (.all, true, ['a', 'b']),
      (const .only(['a']), true, ['a']),
      (const .only([]), true, <String>[]),
    ]) {
      expect(trust.isTrusted, isTrusted);
      expect(['a', 'b'].where(trust.allows), allowed);
    }
  });
}
