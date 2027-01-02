import 'package:code_studio_parity/scenarios/code_editor.dart';
import 'package:donaco/donaco.dart';

import 'measure.dart';

/// The same work as in `word_highlighter.ts`: the marks of the word at the cursor, in a
/// text of 100,000 lines, and what it costs to move on.
void main() {
  const lines = 100000;
  final store = DisposableStore();
  final services = store.add(
    createEditorServices(
      store,
      [],
      contributions: const [WordHighlighter.contribution],
    ),
  );
  final content = [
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
  ];
  content[50007] = '     e';
  final text = services.createText(content.join('\n'));
  final editor = CodeEditor(services, text: text)
    ..configuration.environment = const EditorEnvironment(
      width: 100,
      height: 100,
    );
  editor.viewModel.hasFocus = true;
  final highlighter = WordHighlighter.of(editor)!;

  Selection cursor(int line, int column) =>
      Selection(line, column, line, column);
  const middle = lines ~/ 2 + 3;

  void words(String name, List<Selection> places) {
    var i = 0;
    measure(name, 1, (_) {
      editor.selection = places[i++ % places.length];
      highlighter.trigger();
    });
    editor.selection = places.first;
    highlighter.trigger();
    check(
      name,
      text
          .getAllDecorations()
          .where((it) => it.options.className == 'wordHighlightText')
          .length,
    );
  }

  void moves(String name) {
    var i = 0;
    measure(name, 1, (_) => editor.selection = cursor(middle, 15 + i++ % 2));
  }

  /// The view goes down by [step] with each scroll, and from the end to the top.
  void scrolls(String name, int step) {
    const height = lines * 15;
    var i = 0;
    measure(
      name,
      1,
      (_) => editor.scrollTo(top: (i++ * step % height).toDouble()),
    );
  }

  words('a word that is there once', [
    cursor(middle, 15),
    cursor(middle + 10, 15),
  ]);
  words('a word of one letter that is there once', [
    cursor(50008, 6),
    cursor(middle, 15),
  ]);
  moves('a move with the mark of one word');
  scrolls('a scroll by 3 lines with the mark of one word', 45);
  words('a frequent word', [cursor(middle, 28), cursor(middle, 9)]);
  moves('a move with the marks of a frequent word');
  scrolls('a scroll by 3 lines with a frequent word', 45);
  scrolls('a scroll to another place with a frequent word', 611953);
  editor.dispose();
  text.dispose();
  store.dispose();
}
