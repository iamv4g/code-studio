// Upstream has no tests for this.
import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/timers.dart';
import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';

class const _SymbolMarks() implements IDocumentHighlightProvider {
  @override
  Never noSuchMethod(Invocation invocation) => fail('Nobody asks it');
}

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  CodeEditor create(String text, {EditorOptions? options}) => createWholeEditor(
    text,
    // The marks of a symbol and the folded lines have their own tests, and timers.
    services: createTestServices(
      contributions: [
        for (final it in EditorServices.defaultContributions)
          if (it != WordHighlighter.contribution &&
              it != FoldingController.contribution)
            it,
      ],
    ),
    options: options,
  )..viewModel.hasFocus = true;

  List<ModelDecoration> decorationsOf(CodeEditor editor) => [
    for (final decoration in editor.text.getAllDecorations())
      if (decoration.options.className == 'selectionHighlight') decoration,
  ];

  /// The line and the column where each mark begins.
  List<(int, int)> marks(CodeEditor editor) => [
    for (final ModelDecoration(:range) in decorationsOf(editor))
      (range.startLineNumber, range.startColumn),
  ]..sort((a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1));

  /// How often a decoration came or went while [act] ran.
  int changesIn(CodeEditor editor, void Function() act) {
    var count = 0;
    final listener = editor.text.onDidChangeDecorations.listen((_) => count++);
    act();
    listener.dispose();
    return count;
  }

  FindReplaceState stateOf(CodeEditor editor) =>
      FindController.of(editor)!.state;

  group('The marks', () {
    test('are at the other places with the text, at once', () {
      final editor = create('foo Foo\nxfoo')
        ..selection = const Selection(1, 1, 1, 4);
      expect(marks(editor), [(1, 5), (2, 2)]);
      editor.selection = const Selection(1, 5, 1, 7);
      expect(marks(editor), [(1, 1), (2, 2)]);
      editor.selection = const Selection(1, 5, 1, 5);
      expect(marks(editor), isEmpty);
    });

    test('follow how the next match is looked for', () {
      final editor = create('foo Foo\nxfoo foo')
        ..selection = const Selection(1, 1, 1, 4);
      final state = stateOf(editor)..change(matchCase: true, moveCursor: false);
      expect(marks(editor), [(2, 2), (2, 6)]);
      state.change(wholeWord: true, moveCursor: false);
      expect(marks(editor), [(2, 6)]);
      editor.updateOptions(
        EditorOptions(selectedTextMatchMode: .caseInsensitive),
      );
      expect(marks(editor), [(1, 5), (2, 2), (2, 6)]);
    });

    test('are those around the lines in view if there are too many', () {
      final editor = create(List.filled(3000, 'foo Foo').join('\n'))
        ..selection = const Selection(3, 1, 3, 4);
      void showLine(int line) => editor.scrollTo(
        top: editor.viewModel.viewLayout
            .getVerticalOffsetForLineNumber(line)
            .toDouble(),
      );
      // 999 with the selected one
      expect(marks(editor), hasLength(998));
      expect(marks(editor).last, (500, 1));
      expect(changesIn(editor, () => showLine(400)), 0);
      expect(changesIn(editor, () => showLine(2001)), 1);
      expect(marks(editor), hasLength(999));
      expect(marks(editor).first, (1756, 5));
      expect(marks(editor).last, (2255, 5));

      // The selected place is not in a mark when it comes back.
      showLine(1);
      expect(marks(editor), hasLength(998));
      expect(marks(editor), isNot(contains((3, 1))));
      editor.selection = const Selection(3, 1, 3, 1);
      expect(marks(editor), isEmpty);
      showLine(2001);
      expect(marks(editor), isEmpty);
    });

    test('go with the cursor in a long line', () {
      for (final count in const [4000, 50000]) {
        final editor = create(List.filled(count, 'foo').join(' '));
        void select(int i) =>
            editor.selection = Selection(1, 4 * i + 1, 1, 4 * i + 4);
        select(0);
        expect(marks(editor).first, (1, 5));
        expect(marks(editor), hasLength(998));
        select(3000);
        expect(marks(editor), hasLength(998));
        expect(marks(editor), contains((1, 4 * 3001 + 1)));
        expect(changesIn(editor, () => select(3001)), 1);
      }
    });

    test('around the lines in view wait for the pause after a change', () {
      withTimers((timers) {
        final editor = create(List.filled(3000, 'foo bar').join('\n'))
          ..selection = const Selection(3, 1, 3, 4);
        editor.text.applyEdits([
          const .new(range: Range(2001, 1, 2001, 4), text: 'baz'),
        ]);
        editor.scrollTo(
          top: editor.viewModel.viewLayout
              .getVerticalOffsetForLineNumber(1999)
              .toDouble(),
        );
        expect(marks(editor).last, (999, 1));
        timers.elapse(300);
        expect(marks(editor), contains((2000, 1)));
        expect(marks(editor), isNot(contains((2001, 1))));
        expect(timers.activeCount, 0);
      });
    });

    test('are only those of whole words after the word at a cursor', () {
      final editor = create('foo Foo\nxfoo foo')
        ..selection = const Selection(1, 2, 1, 2);
      expect(marks(editor), isEmpty);
      MultiCursorCommands.addNextMatch.executeJson(editor);
      expect(marks(editor), [(2, 6)]);
      MultiCursorCommands.addNextMatch.executeJson(editor);
      expect(marks(editor), isEmpty);
      // It is over, and the same text is selected as by hand.
      stateOf(editor).change(wholeWord: false, moveCursor: false);
      expect(marks(editor), [(1, 5), (2, 2)]);
    });

    test('are of what is selected now, not of the matches of before', () {
      final editor = create('foo foo foo bar bar')
        ..selection = const Selection(1, 1, 1, 4);
      MultiCursorCommands.addNextMatch.executeJson(editor);
      expect(marks(editor), [(1, 9)]);
      editor.selection = const Selection(1, 13, 1, 16);
      expect(marks(editor), [(1, 17)]);
    });

    test(
      'are not those of a session that ends with the focus or an option',
      () {
        for (final end in <void Function(CodeEditor)>[
          (editor) => editor.viewModel.hasFocus = false,
          (editor) => editor.updateOptions(
            EditorOptions(selectedTextMatchMode: .caseInsensitive),
          ),
        ]) {
          final editor = create('foo foo')
            ..selection = const Selection(1, 2, 1, 2);
          MultiCursorCommands.moveToNextMatch.executeJson(editor);
          editor.text.applyEdits([
            const .new(range: Range(1, 8, 1, 8), text: ' xfoo'),
          ]);
          end(editor);
          expect(marks(editor), [(1, 5), (1, 10)]);
        }
      },
    );

    test('share no text with a selection', () {
      final editor = create('ababa aba aaaa')
        ..selection = const Selection(1, 3, 1, 6);
      // The first match would be at column 1.
      expect(marks(editor), [(1, 7)]);
      editor.selection = const Selection(1, 12, 1, 14);
      expect(marks(editor), isEmpty);
      editor.selection = const Selection(1, 13, 1, 15);
      expect(marks(editor), [(1, 11)]);
    });

    test('are there with several cursors that select the same', () {
      final editor = create('foo Foo\nfoo foo bar\n');
      const first = Selection(1, 1, 1, 4);
      editor.selections = const [first, Selection(2, 1, 2, 4)];
      expect(marks(editor), [(1, 5), (2, 5)]);
      editor.selections = const [first, Selection(1, 5, 1, 8)];
      expect(marks(editor), [(2, 1), (2, 5)]);
      editor.updateOptions(
        EditorOptions(selectedTextMatchMode: .caseSensitive),
      );
      expect(marks(editor), isEmpty);
      for (final other in const [
        Selection(2, 9, 2, 12),
        Selection(3, 1, 3, 1),
        Selection(2, 1, 2, 3),
      ]) {
        editor.selections = [first, other];
        expect(marks(editor), isEmpty);
      }
    });

    test('are not there for blanks and for long texts', () {
      final editor = create('\t \t \na-a-\nb b');
      void expectMarks(Selection selection, List<(int, int)> expected) {
        editor.selection = selection;
        expect(marks(editor), expected);
      }

      expectMarks(const Selection(1, 1, 1, 3), []);
      editor.updateOptions(EditorOptions(selectionHighlightMaxLength: 2));
      expectMarks(const Selection(2, 1, 2, 3), [(2, 3)]);
      expectMarks(const Selection(3, 1, 3, 4), []);
      editor.updateOptions(EditorOptions(selectionHighlightMaxLength: 1));
      expectMarks(const Selection(2, 1, 2, 3), []);
      expectMarks(const Selection(2, 1, 2, 2), [(2, 3)]);
      editor.updateOptions(EditorOptions(selectionHighlightMaxLength: 0));
      expectMarks(const Selection(2, 1, 2, 3), [(2, 3)]);
    });

    test('are for several lines only if the user wants that', () {
      final editor = create('a\nb\na\nb')
        ..text.setEol(.crlf)
        ..selection = const Selection(1, 1, 2, 2);
      expect(marks(editor), isEmpty);
      editor.updateOptions(
        EditorOptions(
          selectionHighlightMultiline: true,
          // One break is one character.
          selectionHighlightMaxLength: 3,
        ),
      );
      expect(marks(editor), [(3, 1)]);
    });

    test('are away while they are off', () {
      final editor = create('a a')..selection = const Selection(1, 1, 1, 2);
      expect(marks(editor), hasLength(1));
      editor.updateOptions(EditorOptions(selectionHighlight: false));
      expect(marks(editor), isEmpty);
      editor.selection = const Selection(1, 3, 1, 4);
      stateOf(editor).change(wholeWord: true, moveCursor: false);
      expect(marks(editor), isEmpty);
      editor.updateOptions(EditorOptions(selectionHighlight: true));
      expect(marks(editor), [(1, 1)]);
    });

    test('follow each option at once, also if they were off at first', () {
      final editor = create(
        'a.a a-a',
        options: EditorOptions(selectionHighlight: false),
      )..selection = const Selection(1, 1, 1, 2);
      void expectAfter(EditorOptions options, List<(int, int)> expected) {
        editor.updateOptions(options);
        expect(marks(editor), expected);
      }

      const all = [(1, 3), (1, 5), (1, 7)];
      expectAfter(EditorOptions(selectionHighlight: true), all);
      editor.selection = const Selection(1, 1, 1, 4);
      expect(marks(editor), isEmpty);
      editor.selection = const Selection(1, 5, 1, 8);
      expect(marks(editor), isEmpty);
      editor.selection = const Selection(1, 1, 1, 2);
      stateOf(editor).change(wholeWord: true, moveCursor: false);
      expect(marks(editor), all);
      expectAfter(EditorOptions(wordSeparators: '. '), [(1, 3)]);
      editor.selection = const Selection(1, 1, 1, 4);
      stateOf(editor).change(wholeWord: false, moveCursor: false);
      editor.text.setValue('ab ab');
      editor.selection = const Selection(1, 1, 1, 3);
      expect(marks(editor), [(1, 4)]);
      expectAfter(EditorOptions(selectionHighlightMaxLength: 1), []);
      expectAfter(EditorOptions(selectionHighlightMaxLength: 2), [(1, 4)]);
    });

    test('leave the overview ruler to those of the symbols', () {
      final editor = create('a a')..selection = const Selection(1, 1, 1, 2);
      bool isInOverviewRuler() =>
          decorationsOf(editor).single.options.overviewRuler != null;

      expect(isInOverviewRuler(), isTrue);
      editor.services.languageFeatures.documentHighlight.register(
        const LanguageFilter(language: '*'),
        const _SymbolMarks(),
      );
      editor.selection = const Selection(1, 3, 1, 4);
      expect(isInOverviewRuler(), isFalse);
      editor.updateOptions(EditorOptions(occurrencesHighlight: .off));
      expect(isInOverviewRuler(), isTrue);
    });
  });

  group('Beside the find box', () {
    test('the box marks the same places by itself', () {
      final editor = create('foo Foo foo bar bar')
        ..selection = const Selection(1, 1, 1, 4);
      final find = FindController.of(editor)!;
      final state = find.state;
      expect(marks(editor), hasLength(2));
      find.start();
      expect(marks(editor), hasLength(2));
      state.change(searchString: 'foo', moveCursor: false);
      expect(marks(editor), isEmpty);
      // The text of the box is compared as it looks for it.
      state.change(searchString: 'FOO', moveCursor: false);
      expect(marks(editor), isEmpty);
      state.change(searchString: 'FO', moveCursor: false);
      expect(marks(editor), hasLength(2));
      state.change(searchString: 'foo', isRegex: true, moveCursor: false);
      expect(marks(editor), hasLength(2));
      state.change(isRegex: false, moveCursor: false);
      expect(marks(editor), isEmpty);
      editor.updateOptions(
        EditorOptions(selectedTextMatchMode: .caseSensitive),
      );
      expect(marks(editor), [(1, 9)]);
      state
        ..change(searchString: 'FOO', matchCase: true, moveCursor: false)
        ..change(wholeWord: true, moveCursor: false);
      expect(marks(editor), [(1, 9)]);
    });

    test('the marks come when a session goes on without the box', () {
      final editor = create('foo foo foo')
        ..selection = const Selection(1, 1, 1, 4);
      FindController.of(editor)!.start();
      stateOf(editor).change(searchString: 'foo', moveCursor: false);
      editor.viewModel.hasFocus = false;
      MultiCursorCommands.addNextMatch.executeJson(editor);
      expect(marks(editor), isEmpty);
      // The keyboard is somewhere else.
      stateOf(editor).change(isRevealed: false, moveCursor: false);
      expect(editor.hasTextFocus, isFalse);
      expect(marks(editor), [(1, 9)]);
    });

    test('the marks go and come with the keyboard', () {
      final editor = create('foo foo bar bar');
      FindController.of(editor)!.start();
      stateOf(editor).change(searchString: 'foo', moveCursor: false);
      editor.selection = const Selection(1, 9, 1, 12);
      expect(marks(editor), [(1, 13)]);
      editor.viewModel.hasFocus = false;
      expect(marks(editor), isEmpty);
      editor.viewModel.hasFocus = true;
      expect(marks(editor), [(1, 13)]);
      // Without the box they stay.
      stateOf(editor).change(isRevealed: false, moveCursor: false);
      editor.viewModel.hasFocus = false;
      expect(marks(editor), [(1, 13)]);
    });

    test('nothing is marked for what is in it', () {
      final editor = create('foo foo\nbar bar')
        ..selection = const Selection(1, 1, 1, 4);
      FindController.of(editor)!.start();
      editor.viewModel.hasFocus = false;
      stateOf(editor).change(searchString: 'ba.', moveCursor: false);
      expect(marks(editor), isEmpty);
      stateOf(editor).change(isRegex: true, moveCursor: false);
      expect(marks(editor), isEmpty);
      MultiCursorCommands.addNextMatch.executeJson(editor);
      expect(marks(editor), isEmpty);
    });
  });

  group('Work', () {
    test('there is none without a selection', () {
      withTimers((timers) {
        final editor = create('foo foo');
        timers.elapse(1000);
        expect(timers.activeCount, 0);
        expect(
          changesIn(
            editor,
            () => editor.selection = const Selection(1, 2, 1, 2),
          ),
          0,
        );
        editor.type('a');
        expect(timers.activeCount, 0);
        editor.dispose();
      });
    });

    test('only what is another one changes', () {
      final editor = create('a a a a')..selection = const Selection(1, 1, 1, 2);
      Set<String> ids() => {for (final it in decorationsOf(editor)) it.id};
      final before = ids();
      expect(before, hasLength(3));
      MultiCursorCommands.addNextMatch.executeJson(editor);
      expect(before.containsAll(ids()), isTrue);
      expect(marks(editor), [(1, 5), (1, 7)]);
      MultiCursorCommands.moveToNextMatch.executeJson(editor);
      expect(marks(editor), [(1, 3), (1, 7)]);
      // The other way round nothing is another place.
      expect(
        changesIn(editor, () {
          editor.selections = const [
            Selection(1, 6, 1, 5),
            Selection(1, 1, 1, 2),
          ];
        }),
        0,
      );
    });

    test('the text changes while something is selected', () {
      withTimers((timers) {
        final editor = create('foo\nfoo')
          ..selection = const Selection(1, 1, 1, 4);
        editor.text.applyEdits([
          const .new(range: Range(2, 4, 2, 4), text: '\nfoo'),
        ]);
        expect(marks(editor), [(2, 1)]);
        timers.elapse(299);
        expect(marks(editor), [(2, 1)]);
        timers.elapse(1);
        expect(marks(editor), [(2, 1), (3, 1)]);
        expect(timers.activeCount, 0);

        // A move does not wait.
        editor.text.applyEdits([
          const .new(range: Range(3, 4, 3, 4), text: '\nfoo'),
        ]);
        editor.selection = const Selection(2, 1, 2, 4);
        expect(marks(editor), [(1, 1), (3, 1), (4, 1)]);
        expect(timers.activeCount, 0);
        editor.dispose();
      });
    });

    test('a place that comes with the text gets its mark', () {
      withTimers((timers) {
        final editor = create('foo\nbar')
          ..selection = const Selection(1, 1, 1, 4);
        editor.updateOptions(EditorOptions(selectionHighlightMaxLength: 2));
        editor.text.applyEdits([
          const .new(range: Range(2, 1, 2, 4), text: 'fo'),
        ]);
        // Nothing was marked, but there is a selection that can have another text now.
        expect(timers.activeCount, 1);
        editor.text.applyEdits([
          const .new(range: Range(1, 3, 1, 4), text: ''),
        ]);
        timers.elapse(300);
        expect(marks(editor), [(2, 1)]);
        editor.dispose();
      });
    });

    test('another text begins without marks', () {
      final editor = create('foo foo')..selection = const Selection(1, 1, 1, 4);
      final first = editor.text;
      final other = editor.services.createText('foo foo foo');
      addTearDown(other.dispose);
      editor.setText(other);
      expect(marks(editor), isEmpty);
      expect(
        first.getAllDecorations().where(
          (it) => it.options.className == 'selectionHighlight',
        ),
        isEmpty,
      );
      editor.selection = const Selection(1, 1, 1, 4);
      expect(marks(editor), hasLength(2));
      editor
        ..setText(null)
        ..updateOptions(EditorOptions(selectionHighlightMultiline: true))
        ..setText(first);
    });

    test('another text in the middle of a session keeps its decorations', () {
      final editor = create('foo foo foo');
      // After 52 texts the ids begin again.
      final others = [
        for (var i = 0; i < 52; i++) editor.services.createText('foo'),
      ];
      for (final text in others) {
        addTearDown(text.dispose);
      }
      List<String> decorate(ITextModel text) => text.deltaDecorations([], [
        for (var i = 0; i < 40; i++)
          ModelDeltaDecoration(
            range: const Range(1, 1, 1, 4),
            options: ModelDecorationOptions(description: 'test'),
          ),
      ]);
      for (final text in others) {
        decorate(text);
      }
      for (final text in others) {
        editor
          ..setText(editor.services.createText('foo foo foo'))
          ..selection = const Selection(1, 1, 1, 4);
        MultiCursorCommands.addNextMatch.executeJson(editor);
        addTearDown(editor.text.dispose);
        editor.setText(text);
        expect(
          text.getAllDecorations().where(
            (it) => it.options.description == 'test',
          ),
          hasLength(40),
        );
      }
    });

    test('a listener of the marks can select something else', () {
      withTimers((timers) {
        final editor = create('foo foo bar bar');
        late IDisposable listener;
        listener = editor.text.onDidChangeDecorations.listen((_) {
          listener.dispose();
          editor.selection = const Selection(1, 9, 1, 12);
        });
        editor.selection = const Selection(1, 1, 1, 4);
        timers.elapse(300);
        expect(marks(editor), [(1, 13)]);
        expect(timers.activeCount, 0);
        editor.dispose();
      });
    });
  });
}
