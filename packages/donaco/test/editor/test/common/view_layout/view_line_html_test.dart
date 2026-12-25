// Not in upstream, whose tests of the HTML are in
// view_line_renderer_test.dart.
import 'package:donaco/src/editor/common/view_layout/view_line_html.dart';
import 'package:test/test.dart';

import '../core/test_line_token.dart';
import 'view_line_renderer_test.dart' show createInput, createPart;

void main() {
  test('the number of characters left out has a unit', () {
    for (final (count, expected) in [
      (1, '1 chars'),
      (1023, '1023 chars'),
      (1024, '1.0 KB'),
      (1536, '1.5 KB'),
      (1024 * 1024 - 1, '1024.0 KB'),
      (1024 * 1024, '1.0 MB'),
      (3000000, '2.9 MB'),
      // Around 1.05, so that one character more in a KB would show
      (1101004, '1.0 MB'),
      (1101005, '1.1 MB'),
    ]) {
      expect(
        createInput(
          lineContent: 'a' * (count + 1),
          lineTokens: TestLineTokens([createPart(count + 1, 1)]),
          stopRenderingLineAfter: 1,
        ).render().toHtml(),
        endsWith(
          '<span class="mtkoverflow">Show more ($expected)</span></span>',
        ),
      );
    }
  });
}
