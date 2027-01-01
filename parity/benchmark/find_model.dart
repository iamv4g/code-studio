import 'package:code_studio_parity/scenarios/code_editor.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/find/browser/find_model.dart';
import 'package:donaco/src/editor/contrib/find/browser/find_state.dart';

import 'measure.dart';

/// The same work as in `find_model.ts`: what the user does in the find box, without the
/// drawing of it.
void main() {
  for (final lines in [100, 100000]) {
    final store = DisposableStore();
    final services = store.add(createEditorServices(store, []));
    final text = services.createText(
      [
        for (var i = 0; i < lines; i += 10) ...[
          'function f$i(a, b) {',
          '    if (a > $i) {',
          '        const value$i = compute(${i * 7919 % 10007}, "text");',
          '    }',
          '',
          '    /*',
          '     * A comment',
          '     */',
          '    return value$i;',
          '}',
        ],
      ].join('\n'),
    );
    final editor = CodeEditor(services, text: text)
      ..configuration.environment = const EditorEnvironment(
        width: 100,
        height: 100,
      );
    final state = FindReplaceState()
      ..change(searchString: 'compute', moveCursor: false);
    final model = FindModel(editor, state);
    final middle = lines ~/ 2 + 3;
    void row(String name, void Function() run) {
      measure('$lines lines: $name', 1, (_) => run());
      check('$lines lines: $name', state.matchesCount);
    }

    void goToMiddle() => editor.selection = Selection(middle, 1, middle, 1);

    // Of each line ten there is one, two, or six and more
    for (final [longer, shorter] in const [
      ['compute', 'comput'],
      ['value1', 'value'],
      ['co', 'c'],
    ]) {
      row('look for $shorter, then $longer', () {
        state
          ..change(searchString: shorter, moveCursor: true)
          ..change(searchString: longer, moveCursor: true);
      });
    }
    row('look for a word that is not there', () {
      state
        ..change(searchString: 'computer', moveCursor: true)
        ..change(searchString: 'computers', moveCursor: true);
    });
    row('look for a regular expression', () {
      state
        ..change(searchString: r'comp\w+\(', isRegex: true, moveCursor: true)
        ..change(searchString: r'comp\w+', isRegex: true, moveCursor: true);
    });
    state.change(searchString: 'compute', isRegex: false, moveCursor: false);
    row('the next match', () {
      goToMiddle();
      model.moveToNextMatch();
    });
    row('the match before', () {
      goToMiddle();
      model.moveToPrevMatch();
    });
    row('a letter in the text', () {
      goToMiddle();
      editor.type('x');
      model.searchNow();
      text.undo();
      model.searchNow();
    });
    state.change(replaceString: 'calculate', moveCursor: false);
    row('replace one', () {
      model
        ..moveToMatch(lines ~/ 20)
        ..replace();
      text.undo();
    });
    row('replace all', () {
      model.replaceAll();
      text.undo();
    });
    model.dispose();
    state.dispose();
    editor.dispose();
    text.dispose();
    store.dispose();
  }
}
