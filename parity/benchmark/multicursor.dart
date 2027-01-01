import 'package:code_studio_parity/scenarios/code_editor.dart';
import 'package:donaco/donaco.dart';

import 'measure.dart';

/// The same work as in `multicursor.ts`: the commands that add cursors, in a text of
/// 100,000 lines of which one in ten has the word.
void main() {
  const lines = 100000;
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
  editor.viewModel.hasFocus = true;

  /// Each run begins with [start], which counts too.
  void row(
    String name,
    EditorCommand<Object?> command,
    List<Selection> start, {
    int times = 1,
  }) {
    final EditorCommand(:id) = command;
    measure(name, 1, (_) {
      editor.selections = start;
      for (var i = 0; i < times; i++) {
        services.commands.execute(id, editor);
      }
    });
    check(name, editor.selections.length);
  }

  List<Selection> cursors(int count) => [
    for (var line = 1; line <= count; line++) Selection(line, 1, line, 1),
  ];
  List<Selection> words(int count) => [
    for (var i = 0; i < count; i++)
      Selection(i * 10 + 3, 24 + '$i'.length, i * 10 + 3, 24 + '$i'.length),
  ];
  const middle = lines ~/ 2 + 3;
  const word = Selection(middle, 28, middle, 28);
  const selected = Selection(middle, 28, middle, 35);

  final many = cursors(10000);
  measure('set 10000 cursors', 1, (_) => editor.selections = many);
  for (final count in const [1, 1000, 5000]) {
    row('$count cursors: one below', AddCursorCommands.insertCursorBelow, [
      ...cursors(count),
    ]);
  }
  row(
    'a cursor below, 200 times',
    AddCursorCommands.insertCursorBelow,
    cursors(1),
    times: 200,
  );
  row(
    '10000 lines: cursors at the ends',
    AddCursorCommands.addCursorsToLineEnds,
    const [Selection(1, 1, 10000, 5)],
  );
  row('the next match', MultiCursorCommands.addNextMatch, const [selected]);
  row('the word, then 200 matches', MultiCursorCommands.addNextMatch, const [
    word,
  ], times: 201);
  row('the match before', MultiCursorCommands.addPreviousMatch, const [
    selected,
  ]);
  row('skip a match', MultiCursorCommands.moveToNextMatch, const [selected]);
  row('all 10000 matches', MultiCursorCommands.selectAllMatches, const [
    selected,
  ]);
  row(
    'the word at 1000 cursors',
    MultiCursorCommands.addNextMatch,
    words(1000),
  );
  // What the marks of the other places cost with each move: one of 999 matches, one that is
  // there once, and without a selection.
  void moves(String name, List<Selection> places) {
    var i = 0;
    measure(name, 1, (_) => editor.selection = places[i++ % places.length]);
    editor.selection = places.first;
    check(
      name,
      text
          .getAllDecorations()
          .where((it) => it.options.className == 'selectionHighlight')
          .length,
    );
  }

  moves('select a frequent word', const [
    Selection(middle, 28, middle, 35),
    Selection(middle, 9, middle, 14),
  ]);
  moves('select a word that is there once', const [
    Selection(middle, 15, middle, 25),
    Selection(middle, 15, middle, 24),
  ]);
  moves('move without a selection', const [
    Selection(middle, 15, middle, 15),
    Selection(middle, 16, middle, 16),
  ]);
  store.dispose();
}
