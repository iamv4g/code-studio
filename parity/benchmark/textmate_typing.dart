import 'dart:convert';

import 'package:avide_textmate/avide_textmate.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';

import 'editor.dart';
import 'measure.dart';
import 'textmate_example.dart';

/// The same work as in `textmate_typing.ts`: what a user does in a large file that a
/// grammar colors, from the key to all that a view reads afterwards.
const _kLineCount = 100000;

TextMateTheme _newTheme() => TextMateTheme(
  [
    {'tokenColors': jsonDecode(kExampleTheme)},
  ],
  foreground: .fromHex('#111111'),
  background: .fromHex('#EEEEEE'),
);

Future<void> main() async {
  final coloring = TextMateColoring(
    languages: kCodeLanguages,
    readGrammar: (_) async => kExampleGrammar,
    theme: _newTheme(),
  )..add(const TextMateLanguage('code', scopeName: 'source.example'));
  await tokenizationRegistry.getOrCreate('code');

  final text = [
    for (var i = 0; i < _kLineCount; i++)
      kExampleLines[i % kExampleLines.length],
  ].join('\n');
  TextModel open() => createCodeModel(
    (PieceTreeTextBufferBuilder()..acceptChunk(text)).finish(),
  );

  measure('file: open and show the start', 1, (_) {
    final model = open();
    keep(readView(model, const Position(1, 1), all: true));
    model.dispose();
  });

  var model = open();
  int tokenize() {
    model.tokenization
      ..resetTokenization()
      ..forceTokenization(_kLineCount);
    return readView(model, const Position(1, 1), all: true);
  }

  measure('file: get all tokens and the brackets', 1, (_) => keep(tokenize()));
  check('start', tokenize());

  // The end of the line with `let`, in the middle of the file.
  const line = _kLineCount ~/ 2 ~/ 23 * 23 + 9;
  final start = Position(line, model.getLineMaxColumn(line));
  final atStart = Selection.fromPositions(start);
  var editor = Editor(model);

  /// Upstream needs more for each edit the more was typed before, so that what edits
  /// starts with a new model.
  void renew() {
    editor.cursors.dispose();
    model.dispose();
    model = open();
    keep(tokenize());
    editor = Editor(model)..select(atStart);
  }

  void undoAll() {
    while (model.canUndo) {
      model.undo();
    }
    keep(editor.show());
  }

  void type(List<String> keys) {
    for (final key in keys) {
      editor.type(key);
      keep(editor.show());
    }
  }

  void row(String label, List<String> keys) {
    if (!isWanted('edit')) return;
    renew();
    type(keys);
    // The states behind the cursor are part of it.
    check(label, editor.show() + readView(model, start, all: true));
    undoAll();
    measure(label, keys.length, (_) {
      editor.select(atStart);
      type(keys);
      undoAll();
    });
  }

  row('edit: type a letter', 'abcdefghijklmnopqrst'.split(''));
  // With a comment behind the cursor all lines after it have to be colored again.
  row('edit: begin a comment', const ['/', '*']);
  row('edit: Enter and a letter', const ['\n', 'a', '\n', 'a']);
  if (isWanted('edit')) {
    final copy = '${text.substring(0, text.indexOf('}\nimport') + 1)}\n' * 4;
    renew();
    measure('edit: paste ${copy.split('\n').length - 1} lines and undo', 1, (
      _,
    ) {
      editor
        ..select(atStart)
        ..paste(copy);
      keep(editor.show());
      undoAll();
    });
  }

  // A page that is not reached yet gets the colors that the lines before it
  // suggest, at once.
  if (!isWanted('theme')) {
    model.dispose();
    coloring.dispose();
    return;
  }
  renew();
  final view = model.onBeforeAttached();
  final page = [(startLineNumber: line - 25, endLineNumber: line + 24)];
  view.setVisibleLines(page, stabilized: true);
  int readPage() {
    var sum = 0;
    for (var i = line - 25; i < line + 25; i++) {
      final tokens = model.tokenization.getLineTokens(i);
      for (var j = 0; j < tokens.count; j++) {
        sum += tokens.getEndOffset(j) + tokens.getForeground(j).value;
      }
    }
    return sum;
  }

  final themes = [_newTheme(), _newTheme()];
  coloring.theme = themes[0];
  check('theme', readPage());
  measure('theme: another one, the page in view', 1, (i) {
    coloring.theme = themes[i & 1];
    keep(readPage());
  });
  measure('theme: another one, all lines', 1, (i) {
    coloring.theme = themes[i & 1];
    model.tokenization.forceTokenization(_kLineCount);
    keep(readPage());
  });
  model
    ..onBeforeDetached(view)
    ..dispose();
  coloring.dispose();
}
