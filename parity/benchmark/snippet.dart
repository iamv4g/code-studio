import 'package:code_studio_parity/scenarios/code_editor.dart';
import 'package:donaco/donaco.dart';

import 'measure.dart';

/// The same work as in `snippet.ts`: a snippet that is put into the text, and what the
/// user does in its placeholders, without the drawing of it.
void main() {
  const loop =
      'for (var \${1:i} = 0; \$1 < \${2:list}.length; \$1++) {\n\t\$0\n}';
  for (final lines in [100, 100000]) {
    final store = DisposableStore();
    final services = store.add(createEditorServices(store, []));
    final text = services.createText(
      [for (var i = 0; i < lines; i++) '    value$i = compute($i, "text");']
          .join('\n'),
      options: editorTextOptions,
    );
    final editor = CodeEditor(services, text: text)
      ..configuration.environment = const EditorEnvironment(
        width: 100,
        height: 100,
      );
    final controller = editor.getContribution(SnippetController.contribution)!;
    void row(String name, void Function() run) {
      measure('$lines lines: $name', 1, (_) => run());
      check('$lines lines: $name', text.getValueLength());
    }

    void placeCursors(int count) => editor.selections = [
      for (var i = 0; i < count; i++)
        switch (i * (lines ~/ count) + 1) {
          final line => Selection(line, 5, line, 5),
        },
    ];

    final [one, many] = [1, lines == 100 ? 100 : 1000];
    for (final cursors in [one, many]) {
      row('insert at $cursors cursors, and undo', () {
        placeCursors(cursors);
        controller.insert(loop);
        text.undo();
      });
      row('go through it at $cursors cursors', () {
        placeCursors(cursors);
        controller
          ..insert(loop)
          ..next()
          ..previous()
          ..next()
          ..next();
        text.undo();
      });
      placeCursors(cursors);
      controller.insert(loop);
      row('a letter in the placeholder at $cursors cursors, and undo', () {
        editor.type('x');
        text.undo();
      });
      controller.cancel();
      while (text.canUndo) {
        text.undo();
      }
    }

    final mirrors = [for (var i = 0; i < 1000; i++) r'$1'].join(' ');
    placeCursors(1);
    controller.insert('$mirrors\$0');
    row('a letter in 1000 mirrors in a line, and undo', () {
      editor.type('x');
      text.undo();
    });
    controller.cancel();
    while (text.canUndo) {
      text.undo();
    }
    final transforms = [
      for (var i = 0; i < 1000; i++) r'${1/(.*)/${1:/upcase}/}',
    ].join(' ');
    row('1000 transforms', () {
      placeCursors(1);
      controller.insert('\${1:name} $transforms\$0');
      controller.next();
      while (text.canUndo) {
        text.undo();
      }
    });
    editor.dispose();
    text.dispose();
    store.dispose();
  }
}
