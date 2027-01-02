// What upstream does not test, or where the port is meant to do something else. See
// "Several cursors" in port/notes/cursor.md.
import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';
import 'limit_warnings.dart';

const _kAddNext = MultiCursorCommands.addNextMatch;
const _kAddPrevious = MultiCursorCommands.addPreviousMatch;
const _kMoveToNext = MultiCursorCommands.moveToNextMatch;
const _kSelectAll = MultiCursorCommands.selectAllMatches;

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  CodeEditor create(
    String text, {
    EditorOptions? options,
    EditorServices? services,
  }) =>
      createWholeEditor(text, options: options, services: services)
        ..viewModel.hasFocus = true;

  void run(CodeEditor editor, EditorCommand<Object?> command) =>
      command.executeJson(editor);

  FindController findOf(CodeEditor editor) => FindController.of(editor)!;

  /// Opens the box with [searchString] and gives it the keyboard.
  FindReplaceState openBox(
    CodeEditor editor,
    String searchString, {
    bool? isRegex,
  }) {
    final find = findOf(editor);
    find.start();
    editor.viewModel.hasFocus = false;
    return find.state
      ..change(searchString: searchString, isRegex: isRegex, moveCursor: false);
  }

  /// Texts of a line: from which column to which one.
  List<(int, int)> columns(CodeEditor editor) => [
    for (final Selection(:startColumn, :endColumn) in editor.selections)
      (startColumn, endColumn),
  ];

  List<int> linesOf(CodeEditor editor) => [
    for (final selection in editor.selections) selection.startLineNumber,
  ];

  group('Select all', () {
    test('leaves the first cursor at what was selected', () {
      final editor = create('abcabcabc')
        ..selection = const Selection(1, 4, 1, 7);
      run(editor, _kSelectAll);
      expect(columns(editor), [(4, 7), (1, 4), (7, 10)]);
    });

    test('leaves the others in the order of the text', () {
      final editor = create('a\na\na\na')
        ..selection = const Selection(3, 1, 3, 2);
      run(editor, _kSelectAll);
      expect(linesOf(editor), [3, 1, 2, 4]);
    });

    test('begins at the match that touches the cursor', () {
      final editor = create('foo\nbar foo')
        ..selection = const Selection(2, 6, 2, 6);
      openBox(editor, 'foo');
      run(editor, _kSelectAll);
      expect(linesOf(editor), [2, 1]);
    });

    test('begins at the first match if none is at the cursor', () {
      final editor = create('x\nfoo\nfoo\ny')
        ..selection = const Selection(4, 1, 4, 1);
      openBox(editor, 'foo');
      run(editor, _kSelectAll);
      expect(linesOf(editor), [2, 3]);
    });

    test('keeps what was selected if there are more than there can be '
        'cursors', () {
      final warnings = <String>[];
      final editor = create(
        List.filled(9, 'foo').join('\n'),
        options: EditorOptions(multiCursorLimit: 3),
        services: createTestServices(notifications: LimitWarnings(warnings)),
      )..selection = const Selection(8, 1, 8, 4);
      run(editor, _kSelectAll);
      expect(linesOf(editor), [8, 1, 2]);
      expect(warnings, hasLength(1));
    });

    test('has no match twice where they could overlap', () {
      final editor = create(
        'aa\naa\nbaaaaa\naa',
        options: EditorOptions(multiCursorLimit: 2),
        services: createTestServices(notifications: LimitWarnings([])),
      );
      for (final (selected, expected) in [
        (4, (4, 6)),
        (5, (4, 6)),
        (3, (2, 4)),
      ]) {
        editor.selection = Selection(3, selected, 3, selected + 2);
        run(editor, _kSelectAll);
        expect(linesOf(editor), [3, 1]);
        expect(columns(editor).first, expected);
      }
    });

    test('has the matches of a search from the top where line breaks could '
        'overlap', () {
      final editor = create(
        'a\n\n\n\n\n\n\n',
        options: EditorOptions(multiCursorLimit: 1),
        services: createTestServices(notifications: LimitWarnings([])),
      )..selection = const Selection(4, 1, 6, 1);
      run(editor, _kSelectAll);
      expect(editor.selections, const [Selection(3, 1, 5, 1)]);

      final other = create(
        'a\na\na\na\na\na',
        options: EditorOptions(multiCursorLimit: 1),
        services: createTestServices(notifications: LimitWarnings([])),
      )..selection = const Selection(5, 1, 6, 2);
      run(other, _kSelectAll);
      expect(other.selections, const [Selection(5, 1, 6, 2)]);
    });

    test('keeps a selection at the top of two parts beyond the limit', () {
      final editor = create(
        List.filled(4, 'a\nb').join('\n'),
        options: EditorOptions(multiCursorLimit: 1),
        services: createTestServices(notifications: LimitWarnings([])),
      )..selections = const [Selection(1, 1, 4, 2), Selection(5, 1, 8, 2)];
      findOf(editor)
        ..start()
        ..toggleSearchScope();
      editor.selection = const Selection(1, 1, 2, 2);
      run(editor, _kSelectAll);
      expect(editor.selections, const [Selection(1, 1, 2, 2)]);
    });

    test('takes exactly as many as there can be', () {
      for (final line in [1, 2, 3]) {
        final editor = create(
          'foo\nfoo\nfoo',
          options: EditorOptions(multiCursorLimit: 3),
        )..selection = Selection(line, 1, line, 4);
        run(editor, _kSelectAll);
        expect(linesOf(editor), [
          line,
          for (final other in [1, 2, 3])
            if (other != line) other,
        ]);
      }
    });

    test('stays within the parts to search in, also when they have moved', () {
      final editor = create('foo\nfoo\nfoo\nfoo\nfoo')
        ..selection = const Selection(2, 1, 4, 1);
      final find = findOf(editor)..start();
      find
        ..toggleSearchScope()
        ..state.change(searchString: 'foo', moveCursor: false);
      editor.text.applyEdits([
        const .new(range: Range(1, 1, 1, 1), text: 'foo\n'),
      ]);
      editor.selection = const Selection(3, 1, 3, 4);
      run(editor, _kSelectAll);
      expect(linesOf(editor), [3, 4]);

      // What is selected can be outside of them.
      editor.selection = const Selection(6, 1, 6, 4);
      run(editor, _kSelectAll);
      expect(linesOf(editor), [3, 4]);
    });

    test('does not add one outside of the parts beyond the limit', () {
      final editor = create(
        List.filled(9, 'foo').join('\n'),
        options: EditorOptions(multiCursorLimit: 2),
        services: createTestServices(notifications: LimitWarnings([])),
      )..selection = const Selection(2, 1, 6, 1);
      final find = findOf(editor)..start();
      find
        ..toggleSearchScope()
        ..state.change(searchString: 'foo', moveCursor: false);
      editor.selection = const Selection(8, 1, 8, 4);
      run(editor, _kSelectAll);
      expect(linesOf(editor), [2, 3]);
    });

    test('begins with the match that touches what was selected beyond the '
        'limit', () {
      final editor = create(
        'a\nb\nc\n\n',
        options: EditorOptions(multiCursorLimit: 1),
        services: createTestServices(notifications: LimitWarnings([])),
      )..selection = const Selection(1, 1, 5, 1);
      findOf(editor)
        ..start()
        ..toggleSearchScope();
      editor.selection = const Selection(4, 1, 5, 1);
      run(editor, _kSelectAll);
      expect(editor.selections, const [Selection(3, 2, 4, 1)]);
    });

    test('keeps what was selected in the first of two parts beyond the '
        'limit', () {
      final editor = create(
        List.filled(9, 'foo').join('\n'),
        options: EditorOptions(multiCursorLimit: 2),
        services: createTestServices(notifications: LimitWarnings([])),
      )..selections = const [Selection(1, 1, 5, 4), Selection(7, 1, 9, 4)];
      final find = findOf(editor)..start();
      find
        ..toggleSearchScope()
        ..state.change(searchString: 'foo', moveCursor: false);
      editor.selection = const Selection(4, 1, 4, 4);
      run(editor, _kSelectAll);
      expect(linesOf(editor), [4, 1]);
    });

    test(
      'leaves the word at the cursor to the next match if it finds nothing',
      () {
        final editor = create('foo\nfoo\nbar')
          ..selection = const Selection(1, 2, 1, 2);
        findOf(editor).state
            .change(searchScope: const [Range(3, 1, 3, 4)], moveCursor: false);
        run(editor, _kSelectAll);
        expect(columns(editor), [(2, 2)]);
        run(editor, _kAddNext);
        expect(editor.selections, [const Selection(1, 1, 1, 4)]);
      },
    );

    test('of an expression in the box leaves the keyboard there', () {
      final editor = create('foo\nfaa');
      openBox(editor, r'f\w+', isRegex: true);
      var hasAsked = false;
      editor.onDidAskForFocus.listen((_) => hasAsked = true);
      run(editor, _kSelectAll);
      expect(linesOf(editor), [1, 2]);
      expect(hasAsked, isFalse);
    });

    test('does nothing without a match', () {
      final editor = create('foo\nfaa');
      openBox(editor, 'bar');
      run(editor, _kSelectAll);
      expect(editor.selections, const [Selection(1, 1, 1, 1)]);
    });

    test('is for a text that can be changed when it is to change them', () {
      final editor = create('foo\nfoo')
        ..selection = const Selection(1, 1, 1, 4);
      const command = MultiCursorCommands.changeAll;
      expect(command.canRun(editor), isTrue);
      run(editor, command);
      expect(linesOf(editor), [1, 2]);
      editor.updateOptions(EditorOptions(readOnly: true));
      expect(command.canRun(editor), isFalse);
      expect(_kSelectAll.canRun(editor), isTrue);
    });
  });

  group('The next match', () {
    test('is one of the expression in the box', () {
      final editor = create('foo\nfaa\nf.+\nfu')
        ..selection = const Selection(1, 1, 1, 4);
      openBox(editor, 'f.+', isRegex: true);
      run(editor, _kAddNext);
      expect(linesOf(editor), [1, 2]);
      run(editor, _kMoveToNext);
      expect(linesOf(editor), [1, 3]);
      editor.selection = const Selection(1, 1, 1, 4);
      run(editor, _kAddPrevious);
      expect(linesOf(editor), [1, 4]);
    });

    test('is in the parts that the box searches in', () {
      final editor = create('foo\nfoo\nfoo\nfoo')
        ..selection = const Selection(2, 1, 4, 1);
      final find = findOf(editor)..start();
      find
        ..toggleSearchScope()
        ..state.change(searchString: 'foo', moveCursor: false);
      editor
        ..selection = const Selection(3, 1, 3, 4)
        ..viewModel.hasFocus = false;
      run(editor, _kAddNext);
      expect(linesOf(editor), [3, 2]);
    });

    test('is of the new text after a change in the box', () {
      final editor = create('foo\nfoo\nbar\nbar')
        ..selection = const Selection(1, 1, 1, 4);
      final state = openBox(editor, 'foo');
      run(editor, _kAddNext);
      expect(linesOf(editor), [1, 2]);
      state.change(searchString: 'bar', moveCursor: false);
      run(editor, _kAddNext);
      expect(linesOf(editor), [1, 2, 3]);
    });

    test('goes on when the box is closed', () {
      final editor = create('foo\nfoo\nfoo')
        ..selection = const Selection(1, 1, 1, 4);
      openBox(editor, 'foo');
      run(editor, _kAddNext);
      findOf(editor).close();
      editor.viewModel.hasFocus = true;
      findOf(editor).state.change(searchString: 'x', moveCursor: false);
      run(editor, _kAddNext);
      expect(linesOf(editor), [1, 2, 3]);
    });

    test('ends with another search in the box', () {
      for (final change in <void Function(FindReplaceState)>[
        (box) => box.change(searchString: 'zz', moveCursor: false),
        (box) => box
          ..change(isRegex: true, moveCursor: false)
          ..change(isRegex: false, moveCursor: false),
        (box) => box.change(matchCase: true, moveCursor: false),
        (box) => box.change(wholeWord: true, moveCursor: false),
      ]) {
        final editor = create('bar\nbar\nfoo')
          ..selection = const Selection(1, 1, 1, 4);
        final box = openBox(editor, 'z');
        run(editor, _kAddNext);
        change(box);
        findOf(editor).close();
        editor.viewModel.hasFocus = true;
        run(editor, _kAddNext);
        // What is selected counts again.
        expect(linesOf(editor), [1, 2]);
      }
    });

    test('ends with the box if that looks for something else then', () {
      final editor = create('bar\nbar\nfoo')
        ..selection = const Selection(1, 1, 1, 4);
      openBox(editor, 'fo').change(wholeWordOverride: true, moveCursor: false);
      run(editor, _kAddNext);
      expect(linesOf(editor), [1]);
      // The choice for whole words was only for the box that is open.
      findOf(editor).close();
      editor.viewModel.hasFocus = true;
      run(editor, _kAddNext);
      expect(linesOf(editor), [1, 2]);
    });

    test('is looked for letter by letter while the box has an expression', () {
      final editor = create('a.b\naxb\na.b')
        ..selection = const Selection(1, 1, 1, 4);
      final state = findOf(editor).state
        ..change(isRegex: true, moveCursor: false);
      run(editor, _kAddNext);
      expect(linesOf(editor), [1, 3]);
      expect(state.searchString, r'a\.b');
      expect(state.isRegex, isTrue);
    });

    test('of a word does not escape it', () {
      final editor = create('a.b\naxb\na.b')
        ..updateOptions(EditorOptions(wordSeparators: ' '))
        ..selection = const Selection(1, 2, 1, 2);
      final state = findOf(editor).state
        ..change(isRegex: true, moveCursor: false);
      run(editor, _kAddNext);
      expect(state.searchString, 'a.b');
      expect(state.isRegex, isFalse);
    });

    test('is none where there is no word', () {
      final editor = create('foo  foo')
        ..selection = const Selection(1, 5, 1, 5);
      for (final command in [
        _kAddNext,
        _kAddPrevious,
        _kMoveToNext,
        _kSelectAll,
      ]) {
        run(editor, command);
        expect(editor.selections, const [Selection(1, 5, 1, 5)]);
      }
      expect(findOf(editor).state.searchString, '');
    });

    test('is none of a text that is too long to look for', () {
      for (final length in [32000, 40000, 600000]) {
        final line = 'aż' * (length ~/ 2);
        for (final mode in SelectedTextMatchMode.values) {
          final editor = create(
            '$line\n$line',
            options: EditorOptions(selectedTextMatchMode: mode),
          )..selection = Selection(1, 1, 1, length + 1);
          for (final command in [_kAddNext, _kAddPrevious, _kSelectAll]) {
            run(editor, command);
            expect(editor.selections, hasLength(length == 32000 ? 2 : 1));
          }
        }
      }
    });

    test('comes into view', () {
      final editor = create('${'foo\n' * 2}${'\n' * 500}foo')
        ..selection = const Selection(2, 1, 2, 4);
      final revealed = RevealedRanges(editor);
      run(editor, _kAddNext);
      expect(revealed.ranges, const [
        (
          Range(503, 1, 503, 4),
          VerticalRevealType.centerIfOutsideViewport,
          ScrollType.smooth,
          horizontally: true,
        ),
      ]);
    });

    test('is said to a screen reader, without what was there', () {
      final said = <String>[];
      final editor = create(
        'foo\nfoo\nfoo',
        services: createTestServices(announce: said.add),
      )..selection = const Selection(1, 1, 1, 4);
      run(editor, _kAddNext);
      run(editor, _kMoveToNext);
      expect(said, [
        'Cursor added: line 2 column 4',
        'Cursor added: line 3 column 4',
      ]);
    });

    test('takes words with the separators of the user', () {
      final editor = create('a-b\na-b\na', options: .new(wordSeparators: ' '))
        ..selection = const Selection(1, 1, 1, 1);
      run(editor, _kAddNext);
      run(editor, _kAddNext);
      expect(columns(editor), [(1, 4), (1, 4)]);
    });
  });

  group('A session', () {
    test('ends with another text', () {
      final editor = create('foo\nfoo')
        ..selection = const Selection(1, 1, 1, 4);
      final first = editor.text;
      run(editor, _kAddNext);
      final other = editor.services.createText('foo\nbar\nbar');
      addTearDown(other.dispose);
      editor
        ..setText(other)
        ..viewModel.hasFocus = true;
      editor.viewModel.setSelections('test', const [
        Selection(2, 1, 2, 4),
      ], .notSet);
      run(editor, _kAddNext);
      expect(linesOf(editor), [2, 3]);
      editor.setText(first);
    });

    test('ends without a text, and nothing happens without one', () {
      final editor = create('foo\nfoo')
        ..selection = const Selection(1, 2, 1, 2);
      run(editor, _kAddNext);
      final state = findOf(editor).state;
      expect(state.wholeWord, isTrue);
      final text = editor.text;
      editor.setText(null);
      expect(state.wholeWord, isFalse);
      final controller = MultiCursorController.of(editor)!
        ..addMatch(isNext: true)
        ..addMatch(isNext: false)
        ..selectAll();
      expect(controller, isNotNull);
      editor.setText(text);
    });

    test('does not begin if a listener takes the text away', () {
      final editor = create('foo\nfoo')
        ..selection = const Selection(1, 1, 1, 4);
      final text = editor.text;
      final listener = findOf(editor).state.onDidChange.listen((event) {
        if (event.has(.searchString)) editor.setText(null);
      });
      run(editor, _kAddNext);
      expect(editor.hasOpenText, isFalse);
      listener.dispose();
      editor.setText(text);
    });

    test('stands a listener that takes the text away with the cursors', () {
      for (final command in [_kAddNext, _kMoveToNext, _kSelectAll]) {
        final editor = create('foo\nfoo\nfoo')
          ..selection = const Selection(1, 1, 1, 4);
        final text = editor.text;
        final listener = editor.onDidChangeCursor.listen(
          (_) => editor.setText(null),
        );
        run(editor, command);
        expect(editor.hasOpenText, isFalse);
        listener.dispose();
        editor.setText(text);
      }
    });

    test('ends when a listener moves the cursors', () {
      final editor = create('foo\nbar\nfoo\nbar\nfoo')
        ..selection = const Selection(1, 1, 1, 4);
      late IDisposable listener;
      listener = editor.onDidChangeCursor.listen((_) {
        listener.dispose();
        editor.selection = const Selection(2, 1, 2, 4);
      });
      run(editor, _kAddNext);
      expect(linesOf(editor), [2]);
      // As upstream it goes on with the text of before, for it did the move itself.
      run(editor, _kAddNext);
      expect(linesOf(editor), [2, 3]);
    });

    test('of a word gives the box its choices back before it is over', () {
      final editor = create('foo foobar\nfoo')
        ..selection = const Selection(1, 2, 1, 2);
      final state = findOf(editor).state;
      run(editor, _kAddNext);
      expect((state.wholeWord, state.matchCase), (true, true));
      expect((state.actualWholeWord, state.actualMatchCase), (false, false));
      editor.selection = const Selection(1, 1, 1, 1);
      expect((state.wholeWord, state.matchCase), (false, false));
      // Nothing listens any more.
      state.change(matchCase: true, moveCursor: false);
      expect((state.wholeWord, state.matchCase), (false, true));
    });
  });

  test('Several cursors that select different things take their words', () {
    final editor = create('foo bar\nfoo bar');
    editor.selections = const [
      Selection(1, 2, 1, 2),
      Selection(2, 6, 2, 6),
      Selection(1, 4, 1, 4),
    ];
    run(editor, _kAddNext);
    expect(editor.selections, const [
      Selection(1, 1, 1, 4),
      Selection(2, 5, 2, 8),
    ]);
    // They have different texts, and select something. Nothing more happens.
    run(editor, _kAddNext);
    expect(editor.selections, const [
      Selection(1, 1, 1, 4),
      Selection(2, 5, 2, 8),
    ]);
    expect(findOf(editor).state.searchString, '');
  });

  test('Keys', () {
    final keys = {
      for (final KeyBinding(:command, :keys, :whileInWidget)
          in MultiCursorCommands.keyBindings)
        command.id: (keys.single, whileInWidget),
    };
    expect(keys, const {
      'editor.action.addSelectionToNextFindMatch': (
        KeyPress(.keyD, ctrlCmd: true),
        true,
      ),
      'editor.action.moveSelectionToNextFindMatch': (
        KeyPress(.keyK, ctrlCmd: true, then: KeyPress(.keyD, ctrlCmd: true)),
        true,
      ),
      'editor.action.selectHighlights': (
        KeyPress(.keyL, ctrlCmd: true, shift: true),
        true,
      ),
      'editor.action.changeAll': (KeyPress(.f2, ctrlCmd: true), false),
    });
  });
}
