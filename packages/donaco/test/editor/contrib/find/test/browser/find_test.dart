// Upstream: src/vs/editor/contrib/find/test/browser/find.test.ts
import 'package:donaco/src/editor/contrib/find/browser/find_decorations.dart';
import 'package:test/test.dart';

import '../../../../test/browser/whole_editor.dart';

void main() {
  test('large match sets keep the match foreground decoration', () {
    final editor = createWholeEditor('match ' * 1001);
    final decorations = FindDecorations(editor);
    addTearDown(decorations.dispose);
    decorations.set(
      editor.text.findMatches(
        'match',
        isRegex: false,
        matchCase: false,
        wordSeparators: null,
        captureMatches: false,
        limitResultCount: 1001,
      ),
      const [],
    );
    final matches = editor.text
        .getAllDecorations()
        .where((it) => it.options.className == 'findMatch')
        .toList();
    expect(matches, hasLength(1001));
    expect(
      {for (final match in matches) match.options.inlineClassName},
      {'findMatchInline'},
    );
  });
}
