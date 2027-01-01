// What the tests of upstream leave out, and what is meant to differ from it.
import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/key_binding.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/contrib/find/browser/find_controller.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';

class _Clipboard() implements IFindClipboard {
  String text = '';
  int reads = 0;

  /// Null answers at once.
  Completer<void>? answer;

  @override
  Future<String> read() async {
    reads++;
    await answer?.future;
    return text;
  }

  @override
  Future<void> write(String text) async => this.text = text;
}

class _Notifications() implements INotificationService {
  final messages = <String>[];

  @override
  void warn(String message) => messages.add(message);

  @override
  void error(Object error) => messages.add('$error');

  @override
  void warnWithChoices(Object message, Object choices) => fail('$message');
}

/// It says that it is too large, which takes more than 256 MB otherwise.
class _LargeText(String text, EditorServices services) extends TextModel {
  this
    : super(
        source: createTextBufferFactory(text),
        languageId: kPlaintextLanguageId,
        creationOptions: kDefaultTextModelCreationOptions,
        undoRedoService: services.undoRedo,
        languageService: services.languages,
        languageConfigurationService: services.languageConfigurations,
      );

  @override
  bool get isTooLargeForHeapOperation => true;
}

/// Types [typed] one after the other, and returns what the box says to each.
class _Input(final List<String> typed) implements IQuickInputWithText {
  final said = <String?>[];
  String? placeholder;
  void Function()? beforeTyping;
  void Function()? afterTyping;

  @override
  Future<String?> input({
    required String placeholder,
    required String? Function(String text) check,
  }) async {
    this.placeholder = placeholder;
    beforeTyping?.call();
    typed.map(check).forEach(said.add);
    afterTyping?.call();
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  (CodeEditor, FindController) create(
    String text, {
    EditorServices? services,
    EditorFindOptions find = const EditorFindOptions(),
    bool readOnly = false,
  }) {
    final editor = createWholeEditor(
      text,
      services: services,
      options: EditorOptions(find: find, readOnly: readOnly),
    );
    return (editor, FindController.of(editor)!);
  }

  List<String> marks(CodeEditor editor) => [
    for (final it in editor.text.getAllDecorations()) it.options.description,
  ];

  group('keys', () {
    // Each key where the text has the keyboard, and in which field it works besides.
    const everywhere = {
      'F3': 'editor.action.nextMatchFindAction',
      'shift+F3': 'editor.action.previousMatchFindAction',
      'ctrl+F3': 'editor.action.nextSelectionMatchFindAction',
      'ctrl+shift+F3': 'editor.action.previousSelectionMatchFindAction',
      'Escape': 'closeFindWidget',
      'shift+Escape': 'closeFindWidget',
      'ctrl+shift+1': 'editor.action.replaceOne',
      'ctrl+alt+Enter': 'editor.action.replaceAll',
      'alt+Enter': 'editor.action.selectAllMatches',
      'ctrl+F': 'actions.find',
    };
    const others = {
      'ctrl+H': 'editor.action.startFindReplaceAction',
      'alt+C': 'toggleFindCaseSensitive',
      'alt+W': 'toggleFindWholeWord',
      'alt+R': 'toggleFindRegex',
      'alt+L': 'toggleFindInSelection',
      'alt+P': 'togglePreserveCase',
    };
    const mac = {
      'ctrl+alt+F': 'editor.action.startFindReplaceAction',
      'ctrl+E': 'actions.findWithSelection',
      'ctrl+G': 'editor.action.nextMatchFindAction',
      'ctrl+shift+G': 'editor.action.previousMatchFindAction',
      'ctrl+alt+C': 'toggleFindCaseSensitive',
      'ctrl+alt+W': 'toggleFindWholeWord',
      'ctrl+alt+R': 'toggleFindRegex',
      'ctrl+alt+L': 'toggleFindInSelection',
      'ctrl+alt+P': 'togglePreserveCase',
    };

    String nameOf(KeyPress key) => [
      if (key.ctrlCmd) 'ctrl',
      if (key.shift) 'shift',
      if (key.alt) 'alt',
      if (key.winCtrl) 'win',
      key.key.name
          .replaceFirst('key', '')
          .replaceFirst('digit', '')
          .replaceFirst('escape', 'Escape')
          .replaceFirst('enter', 'Enter')
          .replaceFirst('f3', 'F3'),
    ].join('+');

    for (final system in OperatingSystem.values) {
      test('of ${system.name}', () {
        final (editor, controller) = create('a');
        Map<String, String> keysIn(FindField? field) {
          controller.focusedField = field;
          return {
            for (final it in FindCommands.keyBindings)
              if (it.when?.call(editor) ?? true)
                for (final key in it.keysOn(system)) nameOf(key): it.command.id,
          };
        }

        final inText = {...everywhere, ...system == .macintosh ? mac : others};
        expect(keysIn(null), inText);
        expect(keysIn(.find), {
          ...inText,
          'Enter': 'editor.action.nextMatchFindAction',
          'shift+Enter': 'editor.action.previousMatchFindAction',
        });
        expect(keysIn(.replace), {
          ...inText,
          'Enter': 'editor.action.replaceOne',
          if (system == .macintosh) 'ctrl+Enter': 'editor.action.replaceAll',
        });
        expect(FindCommands.keyBindings.every((it) => it.whileInWidget), true);
      });
    }
  });

  test('Escape closes the box before it takes the anchor of a selection', () {
    final (editor, controller) = create('a');
    KeyBinding? bindingOfEscape() => findKeyBinding(
      editor.services.keyBindings,
      const KeyPress(.escape),
      editor,
    );
    SelectionAnchorCommands.setSelectionAnchor.execute(editor, null);
    expect(
      bindingOfEscape()?.command,
      SelectionAnchorCommands.cancelSelectionAnchor,
    );
    controller.start();
    expect(bindingOfEscape()?.command, FindCommands.close);
  });

  test('some commands need the open box, or a text to change', () {
    final (editor, controller) = create('a');
    Set<String> off(CodeEditor editor) => {
      for (final it in FindCommands.all)
        if (!it.canRun(editor)) it.id,
    };
    const inBox = {
      'closeFindWidget',
      'editor.action.replaceOne',
      'editor.action.replaceAll',
      'editor.action.selectAllMatches',
    };
    const goToMatch = 'editor.action.goToMatchFindAction';
    expect(off(editor), {...inBox, goToMatch});
    controller.start();
    expect(off(editor), {goToMatch});
    final (readOnly, _) = create('a', readOnly: true);
    expect(off(readOnly), {
      ...inBox,
      goToMatch,
      'editor.action.startFindReplaceAction',
    });
    final (without, _) = (
      createWholeEditor(
        'a',
        services: createTestServices(contributions: const []),
      ),
      null,
    );
    expect(off(without), {for (final it in FindCommands.all) it.id});
  });

  test('nothing is kept or runs while the box is closed', () {
    final (editor, controller) = create('a b a');
    // Those of the cursor.
    final before = marks(editor);
    controller.start(arguments: const FindArguments(searchString: 'a'));
    expect(controller.state.matchesCount, 2);
    expect(marks(editor), hasLength(greaterThan(before.length)));
    var asked = 0;
    editor.onDidAskForFocus.listen((_) => asked++);
    controller.close();
    expect(asked, 1);
    expect(marks(editor), before);
    expect(controller.moveToNextMatch(), false);
    expect(controller.replaceAll(), false);
    editor.text.setValue('a a a a');
    expect(marks(editor), before);
    // The text to search for stays.
    expect(controller.state.searchString, 'a');
  });

  test('another text is searched if the box is open', () {
    final services = createTestServices();
    final (editor, controller) = create('a b a', services: services);
    controller.start(arguments: const FindArguments(searchString: 'a'));
    controller.state.change(
      searchScope: const [Range(1, 1, 1, 2)],
      moveCursor: false,
    );
    expect(controller.state.matchesCount, 1);
    editor.setText(services.createText('a a a'));
    expect(controller.state.searchScope, isEmpty);
    expect(controller.state.matchesCount, 3);
  });

  test('a text that is too large is not changed, and only then it says so', () {
    final notifications = _Notifications();
    final services = createTestServices(notifications: notifications);
    final editor = createWholeEditor(
      '',
      services: services,
      model: _LargeText('b', services),
    );
    final controller = FindController.of(editor)!;
    expect(controller.replaceAll(), isFalse);
    expect(notifications.messages, isEmpty);
    controller.start(
      arguments: const FindArguments(searchString: 'b', replaceString: 'c'),
    );
    expect(controller.replaceAll(), isFalse);
    expect(notifications.messages, [
      'The file is too large to perform a replace all operation.',
    ]);
    expect(editor.text.getLineContent(1), 'b');
  });

  group('the choices', () {
    test('hold for editors that come later', () {
      final services = createTestServices();
      final (_, first) = create('a', services: services);
      final (_, second) = create('a', services: services);
      first.toggleRegex();
      second.toggleMatchCase();
      first
        ..toggleWholeWord()
        ..togglePreserveCase()
        ..toggleWholeWord();
      expect(second.state.isRegex, false);
      final (_, third) = create('a', services: services);
      final FindReplaceState(:isRegex, :matchCase, :wholeWord, :preserveCase) =
          third.state;
      expect(
        (isRegex, matchCase, wholeWord, preserveCase),
        (true, true, false, true),
      );
    });

    test('of one search leave them alone', () {
      final services = createTestServices();
      final (editor, controller) = create('a', services: services);
      controller.state.change(isRegexOverride: true, moveCursor: false);
      expect(controller.state.isRegex, true);
      expect(services.findMemory.choices.isRegex, false);
      expect(editor.isDisposed, false);
    });
  });

  group('the scope', () {
    List<Range> scopesOf(String text, List<Selection> selections) {
      final (editor, controller) = create(text);
      editor.selections = selections;
      controller.toggleSearchScope();
      return controller.state.searchScope;
    }

    test('is what is selected, and with the same key everything again', () {
      final (editor, controller) = create('aa\naa\naa');
      controller.start(arguments: const FindArguments(searchString: 'a'));
      editor.selection = const Selection(1, 1, 3, 1);
      controller.toggleSearchScope();
      expect(controller.state.matchesCount, 4);
      controller.toggleSearchScope();
      expect(controller.state.matchesCount, 6);
    });

    test('is the rest of a line that is selected with its line break', () {
      expect(scopesOf('abcd\nef', const [Selection(1, 3, 2, 1)]), const [
        Range(1, 3, 1, 5),
      ]);
    });

    test('keeps an empty line at its end', () {
      // Upstream takes the last line away twice.
      final (editor, controller) = create('a\n\nb');
      controller.start(
        arguments: const FindArguments(searchString: r'^$', isRegex: true),
      );
      editor.selection = const Selection(1, 1, 3, 1);
      controller.toggleSearchScope();
      expect(controller.state.matchesCount, 1);
    });

    const search = FindArguments(searchString: 'a', replaceString: 'x');

    test('stays with its text when the box begins anew', () {
      // VS Code replaces the lines where it was.
      final (editor, controller) = create('a\na\na\na\na');
      editor.selection = const Selection(2, 1, 3, 2);
      controller.start(updatesSearchScope: true, arguments: search);
      editor.edit([const .new(range: Range(1, 1, 1, 1), text: 'a\na\n')]);
      controller
        ..start()
        ..replaceAll();
      expect(editor.text.getValue(), 'a\na\na\nx\nx\na\na');
    });

    test('keeps an empty last line when the box begins anew', () {
      final (editor, controller) = create('a\n\nb');
      editor.selection = const Selection(1, 1, 3, 1);
      controller.start(
        updatesSearchScope: true,
        arguments: const FindArguments(searchString: r'^$', isRegex: true),
      );
      for (var i = 0; i < 3; i++) {
        controller.start();
        expect(controller.state.matchesCount, 1);
      }
    });

    test('can be there before its lines go', () {
      // VS Code throws, and shows no matches.
      final (editor, controller) = create('a\na\na\na\na');
      editor.selection = const Selection(4, 1, 5, 2);
      controller.toggleSearchScope();
      editor.edit([const .new(range: Range(2, 1, 5, 2), text: '')]);
      controller.start(arguments: search);
      expect(controller.state.isRevealed, true);
      // What is left at the place is the empty last line.
      expect(controller.state.matchesCount, 0);
      controller.toggleSearchScope();
      expect(controller.state.matchesCount, 1);
    });

    test('goes when all of the text is another one', () {
      final (editor, controller) = create('a\na\na');
      editor.selection = const Selection(1, 1, 2, 2);
      controller.start(updatesSearchScope: true, arguments: search);
      expect(controller.state.matchesCount, 2);
      editor.text.setValue('a\na\na\na');
      expect(controller.state.searchScope, isEmpty);
      expect(controller.state.matchesCount, 4);
    });

    test('leaves out cursors that select nothing', () {
      expect(
        scopesOf('abcd\nef', const [
          Selection(1, 1, 1, 3),
          Selection(2, 1, 2, 1),
        ]),
        const [Selection(1, 1, 1, 3)],
      );
      expect(scopesOf('abcd', const [Selection(1, 2, 1, 2)]), isEmpty);
    });
  });

  group('the clipboard for what is searched for', () {
    const find = EditorFindOptions(
      globalFindClipboard: true,
      seedSearchStringFromSelection: .never,
    );

    test('is read when the box opens, and written with each change', () async {
      final clipboard = _Clipboard()..text = 'b';
      final (editor, controller) = create(
        'a b',
        find: find,
        services: createTestServices(findClipboard: clipboard),
      );
      expect(clipboard.reads, 0);
      await FindCommands.find.execute(editor, null).completion;
      expect(controller.state.searchString, 'b');
      expect(controller.state.matchesCount, 1);
      controller.state.change(searchString: 'a', moveCursor: false);
      expect(clipboard.text, 'a');
      expect(clipboard.reads, 1);
    });

    test('keeps what is there when it is empty', () async {
      final clipboard = _Clipboard();
      final (editor, controller) = create(
        'a b',
        find: find,
        services: createTestServices(findClipboard: clipboard),
      );
      controller.state.change(searchString: 'a', moveCursor: false);
      clipboard.text = '';
      await FindCommands.find.execute(editor, null).completion;
      expect(controller.state.searchString, 'a');
    });

    test('can answer when the editor has ended', () async {
      final clipboard = _Clipboard()
        ..text = 'b'
        ..answer = Completer();
      final (editor, controller) = create(
        'a b',
        find: find,
        services: createTestServices(findClipboard: clipboard),
      );
      final completion = FindCommands.nextMatch
          .execute(editor, null)
          .completion;
      expect(completion, isNotNull);
      editor.dispose();
      clipboard.answer!.complete();
      await completion;
      expect(controller.state.isRevealed, false);
    });

    group('can answer late', () {
      for (final (name, meanwhile, result)
          in <
            (
              String,
              void Function(CodeEditor editor, FindController controller),
              String,
            )
          >[
            ('and nothing happens', (_, _) {}, 'x\nx\nx\nx'),
            (
              'after a scope was switched on',
              (editor, controller) {
                editor.selection = const Selection(2, 1, 3, 2);
                controller.toggleSearchScope();
              },
              'a\nx\nx\na',
            ),
          ]) {
        test(name, () async {
          final clipboard = _Clipboard();
          final (editor, controller) = create(
            'a\na\na\na',
            find: find,
            services: createTestServices(findClipboard: clipboard),
          );
          await controller.start(
            arguments: const FindArguments(
              searchString: 'a',
              replaceString: 'x',
            ),
          );
          clipboard.answer = Completer();
          final found = FindCommands.find.execute(editor, null).completion;
          meanwhile(editor, controller);
          clipboard.answer!.complete();
          await found;
          controller.replaceAll();
          expect(editor.text.getValue(), result);
        });
      }

      test('after a scope was switched off, or the box closed', () async {
        final clipboard = _Clipboard();
        final (editor, controller) = create(
          'a\na\na\na',
          find: find,
          services: createTestServices(findClipboard: clipboard),
        );
        editor.selection = const Selection(2, 1, 3, 2);
        await controller.start(
          updatesSearchScope: true,
          arguments: const FindArguments(searchString: 'a', replaceString: 'x'),
        );
        expect(controller.state.matchesCount, 2);
        clipboard.answer = Completer();
        var found = FindCommands.find.execute(editor, null).completion;
        // The search goes on.
        expect(controller.moveToNextMatch(), true);
        controller.toggleSearchScope();
        clipboard.answer!.complete();
        await found;
        expect(controller.state.matchesCount, 4);

        clipboard.answer = Completer();
        found = FindCommands.find.execute(editor, null).completion;
        controller.close();
        clipboard.answer!.complete();
        await found;
        expect(controller.state.isRevealed, false);
      });
    });

    test('can fail', () async {
      final clipboard = _Clipboard();
      final (editor, controller) = create(
        'a b',
        find: find,
        services: createTestServices(findClipboard: clipboard),
      );
      controller.state.change(searchString: 'a', moveCursor: false);
      clipboard.answer = Completer();
      final errors = <Object>[];
      final previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
      final found = FindCommands.find.execute(editor, null).completion;
      clipboard.answer!.completeError('nobody answers');
      await found;
      expect(errors, ['nobody answers']);
      expect(
        (controller.state.searchString, controller.state.matchesCount),
        ('a', 1),
      );
    });

    test('is not asked without the option', () async {
      final clipboard = _Clipboard()..text = 'b';
      final (editor, controller) = create(
        'a b',
        services: createTestServices(findClipboard: clipboard),
      );
      await controller.start(arguments: const FindArguments(searchString: 'a'));
      expect(FindCommands.nextMatch.execute(editor, null).completion, null);
      expect((clipboard.reads, clipboard.text), (0, 'b'));
    });
  });

  group('the search for what is selected', () {
    test('escapes it also with several lines', () {
      // Upstream searches for the expression, which is not even one here.
      final (editor, controller) = create('a(\nb\na(\nb');
      controller.toggleRegex();
      editor.selection = const Selection(1, 1, 2, 2);
      FindCommands.findSelected.execute(editor, null);
      expect(controller.state.matchesCount, 2);
    });

    test('takes lines also from a text with other line breaks', () {
      final (editor, controller) = create('a\r\nb\r\na\r\nb');
      editor.selection = const Selection(1, 1, 2, 2);
      FindCommands.findSelected.execute(editor, null);
      expect(controller.state.searchString, 'a\nb');
      expect(controller.state.matchesCount, 2);
    });

    test('takes the word at the cursor', () {
      final (editor, controller) = create('ab x ab\nab');
      editor.position = const Position(1, 2);
      FindCommands.nextSelectionMatch.execute(editor, null);
      expect(editor.selection, const Selection(1, 6, 1, 8));
      FindCommands.previousSelectionMatch.execute(editor, null);
      expect(editor.selection, const Selection(1, 1, 1, 3));
      expect(controller.state.isRevealed, true);
    });

    test('takes nothing that is too long', () {
      final (editor, _) = create('a' * 524288);
      editor.selection = const Selection(1, 1, 1, 524289);
      expect(getSelectionSearchString(editor), null);
      editor.selection = const Selection(1, 1, 1, 524288);
      expect(getSelectionSearchString(editor), hasLength(524287));
    });
  });

  test('F3 says when there is nothing, but not when it opens the box', () {
    final said = <String>[];
    final (editor, controller) = create(
      'a',
      services: createTestServices(announce: said.add),
    );
    controller.state.change(searchString: 'b', moveCursor: false);
    FindCommands.nextMatch.execute(editor, null);
    expect(said, isEmpty);
    FindCommands.nextMatch.execute(editor, null);
    expect(said, ["No results found for 'b'"]);
  });

  test('the field to begin with', () {
    final (editor, controller) = create('ab ab');
    final asked = <FindField>[];
    controller.onDidAskForFocus.listen(asked.add);
    void open() => FindCommands.findAndReplace.execute(editor, null);
    open();
    expect(controller.state.isReplaceRevealed, true);
    editor.selection = const Selection(1, 1, 1, 3);
    open();
    expect(controller.state.searchString, 'ab');
    controller.focusedField = .find;
    editor.selection = const Selection(1, 1, 1, 2);
    open();
    expect(controller.state.searchString, 'ab');
    expect(asked, [FindField.find, FindField.replace, FindField.replace]);
  });

  test('arguments of the wrong type are refused', () {
    final (editor, controller) = create('a');
    CommandStatus run(Object? json) =>
        FindCommands.findWithArguments.executeJson(editor, json).status;
    expect(run(const {'searchString': 1}), CommandStatus.invalidArguments);
    expect(run(const {'isRegex': 'yes'}), CommandStatus.invalidArguments);
    expect(run('a'), CommandStatus.invalidArguments);
    expect(controller.state.isRevealed, false);
    expect(
      run(const {
        'searchString': 'a',
        'replaceString': 'b',
        'matchWholeWord': true,
        'isCaseSensitive': true,
        'preserveCase': true,
      }),
      CommandStatus.ran,
    );
    final state = controller.state;
    expect(
      (state.wholeWord, state.matchCase, state.preserveCase, state.isRegex),
      (true, true, true, false),
    );
    expect(state.isReplaceRevealed, true);
    expect(run(const {'searchString': 'c'}), CommandStatus.ran);
    expect((state.searchString, state.replaceString), ('c', 'b'));
    expect(state.isReplaceRevealed, false);
  });

  test('without a text nothing opens, and nothing fails', () {
    final services = createTestServices(quickInput: _Input(const ['1']));
    final (editor, controller) = create('a', services: services);
    final asked = <FindField>[];
    controller.onDidAskForFocus.listen(asked.add);
    editor.setText(null);
    for (final command in FindCommands.all) {
      if (command.id != 'editor.actions.findWithArgs') {
        services.commands.execute(command.id, editor);
      }
    }
    expect(controller.state.isRevealed, false);
    expect(asked, isEmpty);
    editor.setText(services.createText('a'));
    expect(controller.state.isRevealed, false);
  });

  group('Go to Match', () {
    Future<(CodeEditor, _Input)> go(
      List<String> typed, {
      String searchString = 'a',
      _Notifications? notifications,
    }) async {
      final input = _Input(typed);
      final (editor, controller) = create(
        'a\na\na',
        services: createTestServices(
          quickInput: input,
          notifications: notifications,
        ),
      );
      await controller.start(
        arguments: FindArguments(searchString: searchString),
      );
      input.afterTyping = () {
        final chosen = [
          for (final it in editor.text.getAllDecorations())
            if (it.options.description.startsWith('find-match-quick-access'))
              it.options,
        ];
        expect(chosen, hasLength(input.said.lastOrNull == null ? 2 : 0));
        expect(
          chosen.where((it) => it.className != null && !it.isWholeLine),
          isEmpty,
        );
      };
      await FindCommands.goToMatch.execute(editor, null).completion;
      expect(
        marks(editor).where((it) => it.startsWith('find-match-quick-access')),
        isEmpty,
      );
      return (editor, input);
    }

    test('goes there while the user types', () async {
      final (editor, input) = await go(['2']);
      expect(
        input.placeholder,
        'Type a number to go to a specific match (between 1 and 3)',
      );
      expect(input.said, [null]);
      expect(editor.selection, const Selection(2, 1, 2, 2));
    });

    test('knows the first and the last one', () async {
      final (editor, _) = await go(['1']);
      expect(editor.selection, const Selection(1, 1, 1, 2));
      final (other, _) = await go(['3']);
      expect(other.selection, const Selection(3, 1, 3, 2));
    });

    test('counts from the end with a sign', () async {
      final (editor, _) = await go(['-1']);
      expect(editor.selection, const Selection(3, 1, 3, 2));
      final (other, _) = await go(['-3']);
      expect(other.selection, const Selection(1, 1, 1, 2));
    });

    test('says what is no match', () async {
      final (_, input) = await go(['', '0', '4', '-4', 'x', '-']);
      expect(input.said.toSet(), {'Please type a number between 1 and 3'});
    });

    test('leaves no marks when the text goes meanwhile', () async {
      final input = _Input(const ['1']);
      final (editor, controller) = create(
        'a\na',
        services: createTestServices(quickInput: input),
      );
      await controller.start(arguments: const FindArguments(searchString: 'a'));
      input.beforeTyping = () => editor.setText(null);
      await FindCommands.goToMatch.execute(editor, null).completion;
      expect(input.said, [null]);
      expect(marks(editor).where((it) => it.startsWith('find')), isEmpty);
    });

    test('does not begin without matches', () async {
      final notifications = _Notifications();
      final input = _Input(const []);
      final (editor, controller) = create(
        'a',
        services: createTestServices(
          quickInput: input,
          notifications: notifications,
        ),
      );
      await controller.start(arguments: const FindArguments(searchString: 'b'));
      await FindCommands.goToMatch.execute(editor, null).completion;
      expect(input.placeholder, null);
      expect(notifications.messages, [
        'No matches. Try searching for something else.',
      ]);
    });
  });

  test('selects all matches and gives the keyboard to the text', () {
    final (editor, controller) = create('a b a');
    controller.start(arguments: const FindArguments(searchString: 'a'));
    var asked = 0;
    editor.onDidAskForFocus.listen((_) => asked++);
    FindCommands.selectAllMatches.execute(editor, null);
    expect(editor.selections, hasLength(2));
    expect(asked, 1);
  });

  test('replaces one and all', () {
    final (editor, controller) = create('a b a a');
    controller.start(
      arguments: const FindArguments(searchString: 'a', replaceString: 'x'),
    );
    FindCommands.replaceOne.execute(editor, null);
    FindCommands.replaceOne.execute(editor, null);
    expect(editor.text.getValue(), 'x b a a');
    FindCommands.replaceAll.execute(editor, null);
    expect(editor.text.getValue(), 'x b x x');
  });
}
