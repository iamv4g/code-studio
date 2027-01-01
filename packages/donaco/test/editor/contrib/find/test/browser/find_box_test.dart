// The box to find and to replace in, without its look. Upstream has no tests of it.
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/find/browser/field_history.dart';
import 'package:fake_async/fake_async.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';

class _Clipboard(String text) implements IFindClipboard {
  var text = text;

  @override
  Future<String> read() async => text;

  @override
  Future<void> write(String text) async => this.text = text;
}

/// The box begins empty.
EditorFindOptions _find({
  bool findOnType = true,
  bool loop = true,
  bool globalFindClipboard = false,
  bool addExtraSpaceOnTop = true,
  FindHistory history = .workspace,
  FindHistory replaceHistory = .workspace,
}) => EditorFindOptions(
  seedSearchStringFromSelection: .never,
  findOnType: findOnType,
  loop: loop,
  globalFindClipboard: globalFindClipboard,
  addExtraSpaceOnTop: addExtraSpaceOnTop,
  history: history,
  replaceHistory: replaceHistory,
);

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  final heard = <String>[];
  setUp(heard.clear);

  (CodeEditor, FindController) create(
    String text, {
    IFindMemory? memory,
    IFindClipboard? clipboard,
    EditorOptions? options,
  }) {
    final editor = createWholeEditor(
      text,
      services: createTestServices(
        announce: heard.add,
        findMemory: memory,
        findClipboard: clipboard,
      ),
      options: options ?? EditorOptions(find: _find()),
    );
    return (editor, FindController.of(editor)!);
  }

  FindBox open(
    CodeEditor editor, [
    EditorCommand<void> command = FindCommands.find,
  ]) {
    command.execute(editor, null, 'test');
    return FindController.of(editor)!.box!;
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  final lines = [for (var i = 1; i <= 100; i++) 'line $i'].join('\n');

  test('says all in the language of the user', () async {
    addTearDown(() => messageLookup = null);
    messageLookup = (file, key) =>
        '<${file.split('/').last} $key ${key.startsWith('label.no') ? '' : '{0} {1} {2}'}>';
    final (editor, _) = create('foo foo');
    final box = open(editor);
    expect(
      [for (final button in FindBoxButton.values) button.labelIn(const [])],
      [
        for (final name in [
          'findWidget label.toggleReplaceButton',
          'findInputToggles caseDescription',
          'findInputToggles wordsDescription',
          'findInputToggles regexDescription',
          'replaceInput label.preserveCaseToggle',
          'findWidget label.previousMatchButton',
          'findWidget label.nextMatchButton',
          'findWidget label.toggleSelectionFind',
          'findWidget label.closeButton',
          'findWidget label.replaceButton',
          'findWidget label.replaceAllButton',
        ])
          '<$name {0} {1} {2}>',
      ],
    );
    expect(FindBox.label, startsWith('<findWidget label.findDialog '));
    expect(box.labelOf(.find), startsWith('<findWidget label.find '));
    expect(box.labelOf(.replace), startsWith('<findWidget label.replace '));
    expect(box.count, '<findWidget label.noResults >');
    box.type(.find, 'foo');
    expect(box.count, '<findWidget label.matchesLocation 1 2 undefined>');
    await settle();
    expect(
      heard.last,
      'foo foo, '
      '<findWidget ariaSearchNoResultWithLineNum ${box.count} foo 1:1>',
    );
    box.press(.regex);
    box.type(.find, '(');
    expect(box.fault, startsWith('<findWidget invalidExpression '));
    await settle();
    expect(heard.last, startsWith('<inputBox alertErrorMessage <findWidget'));
  });

  test('is there only while it is open', () {
    final (editor, find) = create('foo foo');
    // What is found stays selected, and has its own marks.
    editor.updateOptions(EditorOptions(selectionHighlight: false));
    int decorations() => editor.text.getAllDecorations().length;
    final before = decorations();
    expect((find.box, editor.overlayWidgets.isEmpty), (null, true));

    final box = open(editor);
    expect(editor.overlayWidgets.all.single.content, box);
    box.type(.find, 'foo');
    box.setHeight(33);
    expect(editor.zones.isEmpty, isFalse);
    expect(open(editor), box);

    box.press(.close);
    expect((find.box, editor.overlayWidgets.isEmpty), (null, true));
    expect(editor.zones.isEmpty, isTrue);
    expect(decorations(), before);
    // Whoever still has it cannot bring anything back.
    box.setHeight(40);
    expect(editor.zones.isEmpty, isTrue);
  });

  test('goes with the editor', () {
    final (editor, find) = create('foo');
    open(editor)
      ..type(.find, 'foo')
      ..setHeight(33);
    editor.dispose();
    expect(find.box, isNull);
  });

  test('searches while something is typed', () {
    final (editor, find) = create('foo bar\nfoo');
    final box = open(editor);
    expect((box.count, box.hasNoResults), ('No results', false));
    box.type(.find, 'foo');
    expect((box.textOf(.find), box.count), ('foo', '1 of 2'));
    expect(editor.selection, const Selection(1, 1, 1, 4));
    box.type(.find, 'foox');
    expect((box.count, box.hasNoResults), ('No results', true));

    box.type(.replace, 'a');
    expect((find.state.replaceString, box.textOf(.replace)), ('a', 'a'));
  });

  test('searches only with Enter if the option says so', () {
    final (editor, find) = create(
      'foo foo',
      options: EditorOptions(find: _find(findOnType: false)),
    );
    final box = open(editor)..type(.find, 'fo');
    expect((box.textOf(.find), find.state.searchString), ('fo', ''));
    box
      ..type(.find, 'foo')
      ..searchForDraft();
    expect((box.textOf(.find), box.count), ('foo', '1 of 2'));
    expect(editor.selection, const Selection(1, 1, 1, 4));
    // What comes from elsewhere takes its place.
    box.type(.find, 'x');
    find.setSearchString('oo');
    expect(box.textOf(.find), 'oo');
    box.searchForDraft();
    expect(find.state.searchString, 'oo');
  });

  test('says how many there are, and which', () {
    final (editor, _) = create(List.filled(20000, 'a').join('\n'));
    final box = open(editor);
    expect(box.countHint, isNull);
    box.type(.find, 'a');
    expect(box.count, '1 of 19999+');
    expect(box.countHint, startsWith('Only the first 19999 results'));
    box.state.changeMatchInfo(matchesPosition: 0, matchesCount: 19999);
    expect(box.count, '? of 19999+');
  });

  test('says what is wrong with an expression', () {
    final (editor, _) = create('foo');
    final box = open(editor)..type(.find, '(fo');
    expect(box.fault, isNull);
    box.press(.regex);
    expect(box.fault, 'Invalid regular expression: Unterminated group');
    box.type(.find, '(fo)');
    expect((box.fault, box.count), (null, '1 of 1'));
    box.type(.find, '');
    expect(box.fault, isNull);
    // As the search takes it.
    box.type(.find, r'\-');
    expect(box.fault, isNotNull);
  });

  test('knows which field has the keyboard as long as it is open', () {
    final (editor, find) = create('foo');
    final box = open(editor);
    var changes = 0;
    box
      ..onDidChange.listen((_) => changes++)
      ..focusedField = .find
      ..focusedField = .find;
    expect((changes, find.focusedField), (1, FindField.find));
    box
      ..press(.close)
      ..focusedField = .replace;
    expect(find.focusedField, isNull);
  });

  group('A screen reader hears', () {
    test('once what came of a key', () async {
      final (editor, _) = create('foo bar\nfoo');
      final box = open(editor)..type(.find, 'foo');
      await settle();
      expect(heard, ["foo bar, 1 of 2 found for 'foo', at 1:1"]);
      heard.clear();
      box.press(.next);
      await settle();
      expect(heard, ["foo, 2 of 2 found for 'foo', at 2:1"]);
      heard.clear();
      box.type(.find, 'x');
      await settle();
      expect(heard, ["No results found for 'x'"]);
      heard.clear();
      box.type(.find, '');
      await settle();
      expect(heard, ['No results found']);
      heard.clear();
      box.type(.find, '(');
      await settle();
      heard.clear();
      // As many as before, but now it is wrong.
      box.press(.regex);
      await settle();
      expect(heard.single, startsWith('Error: Invalid regular expression'));
    });

    test('not all of a very long line', () async {
      final (editor, _) = create('foo${'x' * 5000}');
      open(editor).type(.find, 'foo');
      await settle();
      expect(heard, ["foo${'x' * 997}, 1 of 1 found for 'foo', at 1:1"]);
    });

    test('nothing once it is closed', () async {
      final (editor, _) = create('foo');
      open(editor)
        ..type(.find, 'foo')
        ..press(.close);
      await settle();
      expect(heard, isEmpty);
    });
  });

  group('The buttons', () {
    List<FindBoxButton> enabled(FindBox box) =>
        FindBoxButton.values.where(box.isEnabled).toList();
    List<FindBoxButton> on(FindBox box) =>
        FindBoxButton.values.where(box.isOn).toList();

    test('are on for what they can do', () {
      final (editor, _) = create('foo foo');
      final box = open(editor);
      const always = [
        FindBoxButton.toggleReplace,
        FindBoxButton.matchCase,
        FindBoxButton.wholeWord,
        FindBoxButton.regex,
      ];
      expect(enabled(box), <FindBoxButton>[...always, .close]);
      box.type(.find, 'foo');
      expect(enabled(box), <FindBoxButton>[
        ...always,
        ...const <FindBoxButton>[.previous, .next, .inSelection, .close],
      ]);
      box.press(.toggleReplace);
      expect(enabled(box), FindBoxButton.values);
      expect(on(box), [FindBoxButton.toggleReplace]);
      box.type(.find, 'x');
      expect(enabled(box), isNot(contains(FindBoxButton.next)));
      expect(enabled(box), contains(FindBoxButton.replaceAll));
    });

    test('replace as long as the count stands, and go on in any case', () {
      final (editor, find) = create('foo foo');
      final box = open(editor)
        ..press(.toggleReplace)
        ..type(.find, 'foo');
      for (final (status, count, replaces) in <(FindStatus, String, bool)>[
        (.done, '1 of 2', true),
        (.begun, '1 of 2', true),
        (.searching, 'Searching...', false),
      ]) {
        find.state.changeMatchInfo(
          matchesPosition: 1,
          matchesCount: status == .searching ? 0 : 2,
          status: status,
        );
        expect(box.count, count);
        for (final FindBoxButton it in const [.replace, .replaceAll]) {
          expect(box.isEnabled(it), replaces, reason: '$status $it');
        }
        for (final FindBoxButton it in const [.previous, .next]) {
          expect(box.isEnabled(it), isTrue, reason: '$status $it');
        }
      }
    });

    test('stop at the ends if the search does', () {
      final (editor, _) = create(
        'foo foo',
        options: EditorOptions(find: _find(loop: false)),
      );
      final box = open(editor)..type(.find, 'foo');
      expect((box.isEnabled(.previous), box.isEnabled(.next)), (false, true));
      box.press(.next);
      expect((box.isEnabled(.previous), box.isEnabled(.next)), (true, false));
      editor.updateOptions(EditorOptions(find: _find()));
      expect(box.isEnabled(.next), isTrue);
    });

    test('do not replace in a text that is only read', () {
      final (editor, _) = create('foo');
      final box = open(editor, FindCommands.findAndReplace)..type(.find, 'foo');
      expect(box.showsReplace, isTrue);
      editor.updateOptions(EditorOptions(readOnly: true));
      expect((box.showsReplace, box.isEnabled(.toggleReplace)), (false, false));
      box
        ..press(.toggleReplace)
        ..press(.replaceAll);
      expect((box.showsReplace, editor.text.getValue()), (false, 'foo'));
      editor.updateOptions(EditorOptions(readOnly: false));
      expect((box.showsReplace, box.isEnabled(.toggleReplace)), (false, true));
    });

    test('leave the cursor where it is when the text is only read', () {
      final (editor, find) = create('foo foo');
      open(editor, FindCommands.findAndReplace).type(.find, 'foo');
      editor.selection = const Selection(1, 2, 1, 2);
      editor.updateOptions(EditorOptions(readOnly: true));
      expect(find.state.isReplaceRevealed, isFalse);
      expect(editor.selection, const Selection(1, 2, 1, 2));
      editor.updateOptions(EditorOptions(readOnly: false));
      find.state.change(isReplaceRevealed: true, moveCursor: false);
      editor.updateOptions(EditorOptions(lineHeight: 30));
      expect(find.state.isReplaceRevealed, isTrue);
    });

    test('are told of when the editor has another size', () {
      final (editor, _) = create('foo');
      final box = open(editor);
      var changes = 0;
      box.onDidChange.listen((_) => changes++);
      editor.updateOptions(EditorOptions(cursorBlinking: .solid));
      expect(changes, 0);
      editor.configuration.environment = editor.configuration.environment
          .copyWith(width: 300);
      expect(changes, 1);
    });

    test('do what they say', () {
      final (editor, _) = create('foo Foo foox');
      final box = open(editor)
        ..type(.find, 'foo')
        ..press(.matchCase);
      expect((box.count, on(box).single), ('1 of 2', FindBoxButton.matchCase));
      box.press(.wholeWord);
      expect(box.count, '1 of 1');
      box
        ..press(.matchCase)
        ..press(.next);
      expect(
        (box.count, editor.selection),
        ('2 of 2', const Selection(1, 5, 1, 8)),
      );
      box.press(.previous);
      expect(box.count, '1 of 2');
      box
        ..press(.toggleReplace)
        ..type(.replace, 'bar')
        ..press(.preserveCase)
        ..press(.replace);
      expect(editor.text.getValue(), 'bar Foo foox');
      box.press(.replaceAll);
      expect(editor.text.getValue(), 'bar Bar foox');
    });

    test('go to a match when they change how to search', () {
      for (final button in [
        FindBoxButton.matchCase,
        FindBoxButton.wholeWord,
        FindBoxButton.regex,
      ]) {
        final (editor, _) = create('foo');
        final box = open(editor)..type(.find, 'foo');
        editor.position = const Position(1, 1);
        box.press(button);
        expect(
          editor.selection,
          const Selection(1, 1, 1, 4),
          reason: button.name,
        );
        // The row for the replacement does not.
        editor.position = const Position(1, 1);
        box.press(.toggleReplace);
        expect(box.showsReplace, isTrue);
        expect(editor.selection.isEmpty, isTrue);
      }
    });

    test('go back and forth, also with one match', () {
      final (editor, _) = create('foo a a a');
      final box = open(editor)..type(.find, 'foo');
      expect((box.isEnabled(.next), box.isEnabled(.previous)), (true, true));
      box
        ..type(.find, 'a')
        ..press(.next);
      expect(box.count, '2 of 3');
      box.press(.previous);
      expect(box.count, '1 of 3');
    });

    test('for the selection knows whether there is one', () {
      final (editor, find) = create('foo\nfoo\nfoo\nfoo');
      final box = open(editor)..type(.find, 'foo');
      editor.position = const Position(1, 1);
      expect(box.isEnabled(.inSelection), isFalse);
      var changes = 0;
      final listener = box.onDidChange.listen((_) => changes++);
      editor.position = const Position(1, 2);
      expect(changes, 0);
      editor.selection = const Selection(2, 1, 4, 1);
      expect((box.isEnabled(.inSelection), changes), (true, 1));
      listener.dispose();
      box.press(.inSelection);
      expect((box.isOn(.inSelection), box.count), (true, '1 of 2'));
      box.press(.inSelection);
      expect(box.isOn(.inSelection), isFalse);
      expect(box.count, endsWith('of 4'));
    });

    test('are named with their last key', () {
      final (editor, _) = create('foo');
      final box = open(editor);
      final isMac = operatingSystem == .macintosh;
      expect(box.labelOfButton(.next), 'Next Match (Enter)');
      expect(
        box.labelOfButton(.previous),
        isMac ? 'Previous Match (⇧Enter)' : 'Previous Match (Shift+Enter)',
      );
      expect(
        box.labelOfButton(.matchCase),
        isMac ? 'Match Case (⌥⌘C)' : 'Match Case (Alt+C)',
      );
      expect(box.labelOfButton(.toggleReplace), 'Toggle Replace');
      expect(
        FindBoxButton.next.labelIn(const [
          KeyBinding(FindCommands.nextMatch, [KeyPress(.keyX)], weight: 0),
        ]),
        'Next Match (X)',
      );
    });
  });

  test('keeps the lines to search in when others are selected', () {
    // As VS Code. The button takes the others.
    final (editor, _) = create('foo\nfoo\nfoo\nfoo\nfoo');
    editor.selection = const Selection(1, 1, 3, 1);
    final box = open(editor)
      ..press(.inSelection)
      ..type(.find, 'foo')
      ..focusedField = .find
      ..focusedField = null;
    editor.selection = const Selection(3, 1, 5, 4);
    box.focusedField = .find;
    expect(box.count, '1 of 2');
  });

  test('gives each wish for the keyboard to one', () {
    final (editor, _) = create('foo');
    final box = open(editor);
    expect(
      (box.takeWantedFocus(), box.takeWantedFocus()),
      (FindField.find, null),
    );
    open(editor, FindCommands.findAndReplace);
    expect(box.takeWantedFocus(), isNotNull);
  });

  test('takes what another application searches for', () async {
    final clipboard = _Clipboard('');
    final (editor, _) = create(
      'foo bar',
      clipboard: clipboard,
      options: EditorOptions(find: _find(globalFindClipboard: true)),
    );
    FindCommands.find.execute(editor, null, 'test');
    await settle();
    final box = FindController.of(editor)!.box!..type(.find, 'foo');
    final selection = editor.selection;
    clipboard.text = 'bar';
    editor.viewModel.hasWidgetFocus = true;
    await settle();
    expect((box.textOf(.find), box.count), ('bar', '? of 1'));
    // The user did not ask for a match.
    expect(editor.selection, selection);

    Future<void> comeBackWith(String text) {
      editor.viewModel.hasWidgetFocus = false;
      clipboard.text = text;
      editor.viewModel.hasWidgetFocus = true;
      return settle();
    }

    await comeBackWith('');
    expect(box.textOf(.find), 'bar');
    final answer = comeBackWith('foo');
    box.press(.close);
    await answer;
    expect(FindController.of(editor)!.state.searchString, 'bar');
  });

  group('What was typed before', () {
    FieldHistory createHistory(List<String> texts) {
      var all = texts;
      return FieldHistory(read: () => all, write: (texts) => all = texts);
    }

    test('is not shared by an editor that may not', () {
      final memory = FindMemory()
        ..searches = ['theirs']
        ..replacements = ['theirs'];
      final (editor, _) = create(
        'a',
        memory: memory,
        options: EditorOptions(
          find: _find(history: .never, replaceHistory: .never),
        ),
      );
      for (final field in FindField.values) {
        final box = open(editor)..type(field, 'mine');
        box.press(.close);
        final next = open(editor)..type(field, '');
        next.showPrevious(field);
        expect(next.textOf(field), 'mine');
      }
      expect(memory.searches, ['theirs']);
      expect(memory.replacements, ['theirs']);
    });

    test('goes up and down', () {
      final history = createHistory(['a', 'b', 'c']);
      expect(history.previous(''), 'c');
      expect(history.previous('c'), 'b');
      expect(history.next('b'), 'c');
      expect(history.next('c'), '');
      expect(history.next(''), '');
      expect(history.previous('c'), 'b');
      expect(history.previous('b'), 'a');
      // There it stays, also when the field has something else.
      expect(history.previous('a'), 'a');
      expect(history.previous(''), 'a');
      expect(createHistory([]).previous(''), isNull);
    });

    test('keeps what was not searched for yet', () {
      final history = createHistory(['a']);
      expect(history.previous('new'), 'a');
      expect(history.next('a'), 'new');
    });

    test('does not move what the way has come to', () {
      final history = createHistory(['a', 'b', 'c']);
      expect(history.previous(history.previous('')!), 'b');
      history.add('b');
      expect(history.previous('b'), 'a');
      history
        ..add('c')
        ..add('a');
      expect(history.previous('a'), 'c');
    });

    test('is not kept for ever', () {
      var all = const <String>[];
      final history = FieldHistory(
        read: () => all,
        write: (texts) => all = texts,
      );
      for (var i = 0; i < 150; i++) {
        history.add('$i');
      }
      expect((all.length, all.first, all.last), (100, '50', '149'));
      history
        ..add('')
        ..add('x' * 10001);
      expect(all.last, '149');
      history.add('x' * 10000);
      expect((all.length, all.last.length), (100, 10000));
    });

    test('is kept half a second after the last change', () {
      fakeAsync((async) {
        final memory = FindMemory();
        final (editor, _) = create('foo', memory: memory);
        final box = open(editor, FindCommands.findAndReplace)
          ..type(.find, 'f')
          ..type(.find, 'fo');
        async.elapse(const Duration(milliseconds: 499));
        expect(memory.searches, isEmpty);
        box.type(.replace, 'x');
        async.elapse(const Duration(milliseconds: 500));
        expect(
          [memory.searches, memory.replacements],
          [
            ['fo'],
            ['x'],
          ],
        );

        // Also if the box closes before.
        box
          ..type(.find, 'foo')
          ..press(.close);
        expect(memory.searches, ['fo', 'foo']);
        expect(async.pendingTimers, isEmpty);

        final again = open(editor)..showPrevious(.find);
        expect((again.textOf(.find), again.count), ('fo', '1 of 1'));
        expect(heard, contains('fo'));
        again
          ..showNext(.find)
          ..showNext(.find);
        expect((again.textOf(.find), heard.last), ('', 'Cleared Input'));
        async.flushMicrotasks();
      });
    });

    test('has as the last one what was searched for last', () {
      fakeAsync((async) {
        final memory = FindMemory();
        final (editor, _) = create('foo', memory: memory);
        final box = open(editor)..type(.find, 'mine');
        async.elapse(const Duration(milliseconds: 500));
        // As another editor does it.
        memory.searches = [...memory.searches, 'theirs'];
        // Nothing new came since.
        box.press(.close);
        expect(memory.searches, ['mine', 'theirs']);
        open(editor).press(.close);
        expect(memory.searches, ['mine', 'theirs']);
        async.flushMicrotasks();
      });
    });

    test('is told where nothing stands', () {
      final (editor, find) = create(
        'foo',
        memory: FindMemory()..searches = ['a'],
      );
      final box = open(editor);
      expect(box.placeholderOf(.find), 'Find');
      box.focusedField = .find;
      expect(box.placeholderOf(.find), 'Find (⇅ for history)');
      expect(box.placeholderOf(.replace), 'Replace');
      box.focusedField = .replace;
      expect(box.placeholderOf(.replace), 'Replace');
      expect(find.focusedField, FindField.replace);
    });

    test('stays in the editor if the option says so', () {
      final memory = FindMemory();
      final (editor, _) = create(
        'foo',
        memory: memory,
        options: EditorOptions(find: _find(history: .never)),
      );
      open(editor)
        ..type(.find, 'a')
        ..type(.replace, 'b')
        ..press(.close);
      expect(
        [memory.searches, memory.replacements],
        [
          isEmpty,
          ['b'],
        ],
      );
      final box = open(editor)
        ..type(.find, '')
        ..showPrevious(.find);
      expect(box.textOf(.find), 'a');
    });
  });

  group('The room above the first line', () {
    int zoneTop(CodeEditor editor) =>
        editor.getTopForPosition(const Position(1, 1));

    test('does not move the text on the screen', () {
      final (editor, _) = create(lines);
      editor.scrollTo(top: 100);
      final box = open(editor)..setHeight(33);
      expect((zoneTop(editor), editor.scrollTop), (33, 133));
      box.setHeight(62);
      expect((zoneTop(editor), editor.scrollTop), (62, 162));
      box.setHeight(33);
      expect((zoneTop(editor), editor.scrollTop), (33, 133));
      box.press(.close);
      expect((zoneTop(editor), editor.scrollTop), (0, 100));
    });

    test('moves the text down if what is searched for is under the box', () {
      final (editor, _) = create(lines);
      editor.scrollTo(top: 100);
      open(editor).setHeight(33, movesText: true);
      expect((zoneTop(editor), editor.scrollTop), (33, 100));
    });

    test('takes the room that the editor has there already', () {
      final (editor, _) = create(
        lines,
        options: EditorOptions(padding: const .new(top: 10)),
      );
      final box = open(editor)..setHeight(33);
      expect(zoneTop(editor), 33);
      editor.updateOptions(EditorOptions(padding: const .new(top: 40)));
      expect((zoneTop(editor), editor.zones.isEmpty), (40, true));
      editor.updateOptions(EditorOptions(padding: const .new()));
      expect(zoneTop(editor), 33);
      box.press(.close);
      expect(zoneTop(editor), 0);
    });

    test('begins with a height, however small', () {
      final (editor, _) = create(lines);
      final box = open(editor);
      editor.updateOptions(EditorOptions(padding: const .new(top: 0)));
      editor.updateOptions(EditorOptions(find: _find(loop: false)));
      expect(editor.zones.isEmpty, isTrue);
      for (final height in <double>[1, 2, 1]) {
        box.setHeight(height);
        expect((zoneTop(editor), editor.scrollTop), (height, height));
      }
      box.setHeight(0);
      expect(editor.zones.isEmpty, isTrue);
      expect(editor.scrollTop, 0);
    });

    test('goes and comes with the option', () {
      final (editor, _) = create(
        lines,
        options: EditorOptions(find: _find(addExtraSpaceOnTop: false)),
      );
      open(editor).setHeight(33);
      expect(editor.zones.isEmpty, isTrue);
      editor.updateOptions(EditorOptions(find: _find()));
      expect((zoneTop(editor), editor.scrollTop), (33, 33));
      editor.updateOptions(
        EditorOptions(find: _find(addExtraSpaceOnTop: false)),
      );
      expect((zoneTop(editor), editor.scrollTop), (0, 0));
    });

    test('is there in another text too, at the place that was seen', () {
      final (editor, find) = create(lines);
      final first = editor.text;
      editor.scrollTo(top: 100);
      final box = open(editor)
        ..type(.find, 'line 9')
        ..setHeight(33);
      final seen = editor.scrollTop;
      final state = editor.saveViewState();
      final other = editor.services.createText('other line 9');
      addTearDown(other.dispose);
      editor.setText(other);
      expect((find.box, box.count), (box, '? of 1'));
      expect((zoneTop(editor), editor.scrollTop), (33, 33));

      editor
        ..setText(first)
        ..restoreViewState(state);
      expect((zoneTop(editor), editor.scrollTop), (33, seen));
      editor.setText(null);
      box.press(.close);
      expect(find.box, isNull);
    });
  });

  group('The options without the box', () {
    test('are shown for a moment when one changes', () {
      fakeAsync((async) {
        final (editor, find) = create('foo');
        FindCommands.toggleWholeWord.execute(editor, null, 'test');
        final hint =
            editor.overlayWidgets.all.single.content! as FindOptionsHint;
        expect(FindOptionsHint.buttons.map(hint.isOn), [false, true, false]);
        expect(hint.isOn(.close), isFalse);
        async.elapse(const Duration(milliseconds: 1500));
        hint.press(.regex);
        expect(find.state.isRegex, isTrue);
        async.elapse(const Duration(milliseconds: 1500));
        hint
          ..isUnderMouse = true
          ..press(.regex);
        async.elapse(const Duration(seconds: 9));
        expect(editor.overlayWidgets.isEmpty, isFalse);
        hint.isUnderMouse = false;
        async.elapse(const Duration(seconds: 2));
        expect(editor.overlayWidgets.isEmpty, isTrue);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('go after two seconds without a mouse', () {
      fakeAsync((async) {
        final (editor, find) = create('foo');
        find.highlightFindOptions();
        async.elapse(const Duration(milliseconds: 1999));
        expect(editor.overlayWidgets.isEmpty, isFalse);
        async.elapse(const Duration(milliseconds: 1));
        expect(editor.overlayWidgets.isEmpty, isTrue);
      });
    });

    test('give way to the box', () {
      fakeAsync((async) {
        final (editor, find) = create('foo');
        find.highlightFindOptions();
        final box = open(editor);
        expect(editor.overlayWidgets.all.single.content, box);
        var lights = 0;
        box.onDidHighlightOptions.listen((_) => lights++);
        find
          ..highlightFindOptions(ignoreWhenVisible: true)
          ..toggleRegex();
        expect(lights, 0);
        find.highlightFindOptions();
        expect(lights, 1);
        async.flushMicrotasks();
      });
    });
  });
}
