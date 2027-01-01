import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../test/browser/whole_editor.dart';
import '../../../../test/common/test_text_model.dart';

/// Who listens does something itself, at any moment. Afterwards what the controller says has
/// to be true, and nothing of a snippet that has ended may be left.
void main() {
  const templates = [
    ...[r'${1:a}$0', r'${1:a} ${1/a/b/} ${2:c}$0', r'x$1y$1$0', 'plain'],
    ...[r'${1|a,b|}${2:${3:q}}', r'$0', r'$1', r'${2:f ${1:g}}-$0z'],
  ];

  void run(int seed) {
    final random = Random(seed);
    final texts = [createTextModel('xyz\nabc\n  d'), createTextModel('other')];
    final editor = createWholeEditor('', model: texts.first);
    editor.viewModel.hasFocus = true;
    final controller = editor.getContribution(SnippetController.contribution)!;
    final log = <String>[];
    var depth = 0;
    var left = 0;

    Selection place() =>
        Selection(1, 1 + random.nextInt(4), 1, 1 + random.nextInt(4));
    void act(String from) {
      final what = random.nextInt(18);
      final template = templates[random.nextInt(templates.length)];
      log.add('${'  ' * depth}$from: $what $template');
      expect(log.length, lessThan(200), reason: 'seed $seed has no end');
      depth++;
      switch (what) {
        case 0 || 1 || 2:
          controller.insert(template);
        case 3 || 4 || 5:
          controller.next();
        case 6:
          controller.previous();
        case 7:
          controller.cancel(resetSelection: random.nextBool());
        case 8 || 9:
          controller.apply([
            SnippetEdit(const Range(1, 1, 1, 1), template),
            SnippetEdit(const Range(1, 2, 1, 2), template),
          ]);
        case 10:
          controller.finish();
        // An editor that gets its old text again while it tells of another one removes
        // all its decorations there, also new ones.
        case 11 when from != 'text':
          editor.setText(switch (random.nextInt(3)) {
            0 => null,
            final which => texts[which - 1],
          });
        case 12 when random.nextInt(3) == 0:
          texts.first.setValue('new');
        case 11 || 12:
          break;
        case _ when !editor.hasOpenText:
          break;
        case 13 || 14:
          editor.type('k');
        case 15 || 16:
          editor.selections = [place(), if (random.nextBool()) place()];
        // There is a message for an undo inside of another one.
        case _ when depth == 1:
          editor.text.undo();
          if (random.nextBool()) editor.text.redo();
      }
      depth--;
    }

    void hear(String what) {
      if (left == 0 || depth > 3 || random.nextInt(3) > 0) return;
      left--;
      act(what);
    }

    int countPlaces() => [
      for (final text in texts)
        for (final decoration in text.getAllDecorations())
          if (decoration.options.description.startsWith('snippet')) decoration,
    ].length;

    final listeners = DisposableStore()
      ..add(editor.onDidChangeContent.listen((_) => hear('content')))
      ..add(editor.onDidChangeCursor.listen((_) => hear('cursor')))
      ..add(editor.onDidChangeDecorations.listen((_) => hear('decorations')))
      ..add(editor.onDidChangeText.listen((_) => hear('text')))
      ..add(
        autorun((reader) {
          controller.isInSnippet.read(reader);
          hear('isInSnippet');
        }),
      )
      ..add(
        autorun((reader) {
          controller.choice.read(reader);
          hear('choice');
        }),
      );
    try {
      for (var i = 0; i < 6; i++) {
        left = 3;
        act('user');
        expect(
          (
            countPlaces() > 0,
            controller.enclosingRange != null,
            controller.choiceRange != null,
          ),
          (
            controller.isInSnippet.get(),
            controller.isInSnippet.get(),
            controller.choice.get() != null,
          ),
          reason: 'seed $seed\n${log.join('\n')}',
        );
      }
      left = 0;
      controller.cancel();
      expect(countPlaces(), 0);
    } finally {
      listeners.dispose();
      editor.dispose();
      for (final text in texts) {
        text.dispose();
      }
    }
  }

  test('whatever who listens does, the state is right', () async {
    for (var seed = 0; seed < 1000; seed++) {
      run(seed);
    }
    // An error of who listens comes later.
    await Future<void>.delayed(const Duration(milliseconds: 10));
  });
}
