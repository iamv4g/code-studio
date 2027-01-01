// Upstream: src/vs/editor/contrib/find/test/browser/find.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/find/browser/find_controller.dart';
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

  test('search string at position', () {
    // The cursor is at the very top, of the file, at the first ABC
    final editor = createWholeEditor('ABC DEF\n0123 456');
    expect(getSelectionSearchString(editor), 'ABC');
    // Move cursor to the end of ABC
    editor.position = const Position(1, 3);
    expect(getSelectionSearchString(editor), 'ABC');
    // Move cursor to DEF
    editor.position = const Position(1, 5);
    expect(getSelectionSearchString(editor), 'DEF');
  });

  test('search string with selection', () {
    final editor = createWholeEditor('ABC DEF\n0123 456');
    // Select A of ABC
    editor.selection = const Selection(1, 1, 1, 2);
    expect(getSelectionSearchString(editor), 'A');
    // Select BC of ABC
    editor.selection = const Selection(1, 2, 1, 4);
    expect(getSelectionSearchString(editor), 'BC');
    // Select BC DE
    editor.selection = const Selection(1, 2, 1, 7);
    expect(getSelectionSearchString(editor), 'BC DE');
  });

  test('search string with multiline selection', () {
    final editor = createWholeEditor('ABC DEF\n0123 456');
    // Select first line and newline
    editor.selection = const Selection(1, 1, 2, 1);
    expect(getSelectionSearchString(editor), null);
    // Select first line and chunk of second
    editor.selection = const Selection(1, 1, 2, 4);
    expect(getSelectionSearchString(editor), null);
    // Select end of first line newline and chunk of second
    editor.selection = const Selection(1, 7, 2, 4);
    expect(getSelectionSearchString(editor), null);
  });
}
