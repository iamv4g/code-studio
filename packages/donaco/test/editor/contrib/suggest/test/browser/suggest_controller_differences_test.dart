import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/key_binding.dart';
import 'package:donaco/src/editor/common/commands/replace_command.dart';
import 'package:donaco/src/editor/common/languages.dart' show Command;
import 'package:fake_async/fake_async.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';
import '../../../../test/common/test_text_model.dart';
import 'suggest_items.dart';

/// What no upstream test covers, and where the port does something else on purpose.
void main() {
  ensureNoErrorsAreReportedInTestSuite();

  late LanguageFeatures features;
  late CodeEditor editor;
  late SuggestController controller;
  late List<String> said;
  late List<(String, Object?)> commands;
  late Completer<void> slowCommand;

  void create(String text, int column, [EditorOptions? options]) {
    features = LanguageFeatures();
    said = [];
    commands = [];
    slowCommand = Completer();
    editor = createWholeEditor(
      text,
      services: createTestServices(
        languageFeatures: features,
        // The providers of the tests are for all languages, as the words are.
        settings: {'editor.wordBasedSuggestions': 'off'},
        announce: said.add,
        runApplicationCommand: (id, [arguments]) {
          if (id == 'slow') return slowCommand.future;
          if (id == 'broken') throw StateError('broken');
          commands.add((id, arguments));
        },
        contributions: const [
          SnippetController.contribution,
          SuggestController.contribution,
        ],
      ),
    );
    if (options != null) editor.updateOptions(options);
    editor.viewModel.hasWidgetFocus = true;
    editor.position = Position(1, column);
    controller = SuggestController.of(editor)!;
  }

  setUp(() => create('fo bar', 3));

  String value() => editor.text.getValue();
  String? focused() => controller.list.focused?.item.completion.label;
  List<String> labels() => [
    for (final item in controller.list.items) item.completion.label,
  ];
  CommandStatus run(String id, [Object? arguments]) =>
      editor.runCommand(id, arguments: arguments, source: 'keyboard').status;

  /// What a key does now.
  String? commandOf(KeyPress key) =>
      findKeyBinding(editor.services.keyBindings, key, editor)?.command.id;

  CompletionItem item(
    String text, {
    String? insertText,
    bool isSnippet = false,
    List<String> commitCharacters = const [],
    List<TextReplacement>? edits,
    Command? command,
    Range? range,
    Range? insertRange,
  }) => CompletionItem(
    label: text,
    kind: .method,
    insertText: insertText ?? text,
    insertAsSnippet: isSnippet,
    commitCharacters: commitCharacters,
    additionalTextEdits: edits,
    command: command,
    range: range,
    insertRange: insertRange,
  );

  IDisposable provide(
    List<CompletionItem> items, [
    ProviderResult<CompletionItem> Function(CompletionItem, CancellationToken)?
    resolve,
    ProviderResult<CompletionList> Function()? answer,
  ]) => features.completion.register(
    const LanguageFilter(language: '*'),
    TestProvider(
      (_, _, _, _) => answer == null ? CompletionList(items) : answer(),
      resolve: resolve,
    ),
  );

  Future<void> trigger({bool isAuto = false}) async {
    controller.trigger(isAuto: isAuto);
    await pumpEventQueue();
    for (var i = 0; i < 50 && controller.list.state == .hidden; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
  }

  group('keys', () {
    test('Enter and Tab take the item with the focus', () async {
      provide([item('foo'), item('fob')]);
      expect(commandOf(const KeyPress(.enter)), isNot(contains('uggest')));
      await trigger();
      expect(labels(), ['fob', 'foo']);
      expect(commandOf(const KeyPress(.enter)), 'acceptSelectedSuggestion');
      expect(commandOf(const KeyPress(.tab)), 'acceptSelectedSuggestion');
      expect(commandOf(const KeyPress(.escape)), 'hideSuggestWidget');
      expect(run('selectNextSuggestion'), CommandStatus.ran);
      expect(focused(), 'foo');
      expect(run('acceptSelectedSuggestion'), CommandStatus.ran);
      expect(value(), 'foo bar');
      expect(controller.isVisible, isFalse);
    });

    test('with "smart" Enter takes no item that changes nothing', () async {
      create('foo', 4, .new(acceptSuggestionOnEnter: .smart));
      provide([item('foo'), item('foobar')]);
      await trigger(isAuto: true);
      expect(focused(), 'foo');
      expect(commandOf(const KeyPress(.enter)), isNot(contains('uggest')));
      expect(commandOf(const KeyPress(.tab)), 'acceptSelectedSuggestion');
      run('selectNextSuggestion');
      expect(commandOf(const KeyPress(.enter)), 'acceptSelectedSuggestion');
      // The user has asked for the list.
      await trigger();
      expect(focused(), 'foo');
      expect(commandOf(const KeyPress(.enter)), 'acceptSelectedSuggestion');
    });

    test('with "smart" an item that does more than its text counts', () async {
      for (final (it, takes) in [
        (item('foo'), false),
        (item('foo', isSnippet: true), true),
        (item('foo', edits: const []), true),
        (
          const CompletionItem(
            label: 'foo',
            kind: .method,
            insertText: 'foo',
            filterText: 'oo',
            range: Range(1, 2, 1, 4),
          ),
          true,
        ),
        (item('Foo', insertText: 'Foo'), true),
      ]) {
        create('foo', 4, .new(acceptSuggestionOnEnter: .smart));
        expect(controller.acceptsOnEnter, isTrue);
        provide([it]);
        await trigger(isAuto: true);
        expect(focused(), it.label);
        expect(controller.acceptsOnEnter, takes, reason: '$it');
      }
    });

    test('with "off" Enter begins a line', () async {
      create('fo', 3, .new(acceptSuggestionOnEnter: .off));
      provide([item('foo')]);
      await trigger();
      expect(commandOf(const KeyPress(.enter)), isNot(contains('uggest')));
    });

    test('with one item the arrows go to the text', () async {
      provide([item('foo')]);
      await trigger();
      expect(run('selectNextSuggestion'), CommandStatus.disabled);
      expect(run('selectLastSuggestion'), CommandStatus.disabled);
    });

    test('an item without the focus gets it first', () async {
      create('fo', 3, .new(suggest: const .new(selectionMode: .never)));
      provide([item('foo'), item('fob')]);
      await trigger(isAuto: true);
      expect(controller.isVisible, isTrue);
      expect(focused(), isNull);
      expect(commandOf(const KeyPress(.enter)), isNot(contains('uggest')));
      expect(run('focusAndAcceptSuggestion'), CommandStatus.ran);
      expect(value(), 'fob');
    });

    test('nobody is asked in an editor that is read-only, or for a field', () {
      final text = editor.text;
      final field = createTextModel('fo', isForSimpleWidget: true);
      addTearDown(field.dispose);
      addTearDown(text.dispose);
      provide([item('foo')]);
      editor.setText(field);
      expect(run(SuggestController.triggerCommandId), CommandStatus.disabled);
      editor
        ..setText(text)
        ..position = const Position(1, 3);
      editor.updateOptions(.new(readOnly: true));
      expect(run(SuggestController.triggerCommandId), CommandStatus.disabled);
      editor.updateOptions(.new(readOnly: false));
      expect(run(SuggestController.triggerCommandId), CommandStatus.ran);
      expect(controller.model.activeTrigger?.isAuto, isFalse);
      run('hideSuggestWidget');
      run(SuggestController.triggerCommandId, {'auto': true});
      expect(controller.model.activeTrigger?.isAuto, isTrue);
    });

    test('Escape gives the focus back from the details', () async {
      provide([
        const CompletionItem(
          label: 'foo',
          kind: .method,
          insertText: 'foo',
          documentation: PlainText('more'),
        ),
      ]);
      await trigger();
      run('toggleSuggestionDetails');
      run('toggleSuggestionFocus');
      expect(controller.list.state, SuggestListState.details);
      var asked = 0;
      editor.onDidAskForFocus.listen((_) => asked++);
      run('hideSuggestWidget');
      expect(asked, 1);
      expect(controller.isVisible, isFalse);
    });
  });

  group('a key after a letter, with a long list,', () {
    setUp(() async {
      create('ab', 3);
      provide([
        item('abd1'),
        item('abd2'),
        for (var i = 0; i < 100000; i++) item('abstract_name_$i'),
      ]);
      await trigger(isAuto: true);
      while (!controller.isVisible) {
        await Future<void>.delayed(Duration.zero);
      }
    });

    test('goes to the text if nothing fits anymore', () {
      editor.type('z');
      expect(commandOf(const KeyPress(.enter)), isNot(contains('uggest')));
      expect(commandOf(const KeyPress(.tab)), 'tab');
      expect(controller.isVisible, isFalse);
    });

    test('moves in the new list', () {
      editor.type('d');
      run('selectNextSuggestion');
      expect(focused(), 'abd2');
      run('acceptSelectedSuggestion');
      expect(value(), 'abd2');
    });
  });

  group('the lists of a provider', () {
    late int disposed;
    void provideLists(
      CompletionItem item, [
      ProviderResult<CompletionItem> Function(
        CompletionItem,
        CancellationToken,
      )?
      resolve,
    ]) {
      disposed = 0;
      features.completion.register(
        const LanguageFilter(language: '*'),
        TestProvider(
          (_, _, _, _) => _CountedList([item], () => disposed++),
          resolve: resolve,
        ),
      );
    }

    test('stay until the command of the item has ended', () async {
      provideLists(
        item(
          'foo',
          command: const .new(id: 'slow', title: ''),
        ),
      );
      await trigger();
      run('acceptSelectedSuggestion');
      await pumpEventQueue();
      expect(disposed, 0);
      slowCommand.complete();
      await pumpEventQueue();
      expect(disposed, 1);
    });

    for (final isLate in [false, true]) {
      test('go when ${isLate ? 'late ' : ''}edits are not valid', () async {
        final errors = expectReportedErrors();
        create('x\n', 1);
        editor.position = const Position(2, 1);
        final answer = Completer<CompletionItem?>();
        final edited = item(
          'foo',
          edits: const [
            .new(.new(1, 1, 1, 2), 'a'),
            .new(.new(1, 1, 1, 2), 'b'),
          ],
        );
        if (isLate) {
          provideLists(item('foo'), (_, _) => answer.future);
        } else {
          provideLists(edited);
        }
        await trigger();
        run('acceptSelectedSuggestion');
        await pumpEventQueue();
        expect(editor.text.getValue(), 'x\nfoo');
        expect(disposed, isLate ? 0 : 1);
        answer.complete(edited);
        await pumpEventQueue();
        expect(editor.text.getValue(), 'x\nfoo');
        expect(errors, hasLength(1));
        expect(disposed, 1);
      });
    }

    test('go if the command of the application fails', () async {
      final errors = expectReportedErrors();
      provideLists(
        item(
          'foo',
          command: const .new(id: 'slow', title: ''),
        ),
      );
      await trigger();
      run('acceptSelectedSuggestion');
      slowCommand.completeError('broken');
      await pumpEventQueue();
      expect(errors, ['broken']);
      expect(disposed, 1);
    });

    test('go with Escape if the provider never answers', () async {
      editor.updateOptions(
        EditorOptions(
          quickSuggestions: const .new(
            other: .off,
            comments: .off,
            strings: .off,
          ),
        ),
      );
      provideLists(item('foo'), (_, _) => Completer<CompletionItem?>().future);
      for (var i = 0; i < 2; i++) {
        await trigger();
        run('acceptSelectedSuggestion');
        editor.type(' fo');
      }
      await pumpEventQueue();
      expect(disposed, 0);
      await trigger();
      run('hideSuggestWidget');
      expect(disposed, 3);
    });
  });

  /// A change that begins no step to undo.
  void change() {
    final end = editor.text.fullModelRange.endPosition;
    editor.edit([
      SingleEditOperation(range: .fromPositions(end), text: 'x'),
    ], source: 'test');
  }

  group('the list', () {
    test('says after a while that the providers work', () {
      fakeAsync((time) {
        provide(const [], null, () => Completer<CompletionList?>().future);
        void wait(int milliseconds, SuggestListState state) {
          time.elapse(Duration(milliseconds: milliseconds - 1));
          expect(controller.list.state, SuggestListState.hidden);
          time.elapse(const Duration(milliseconds: 1));
          expect(controller.list.state, state);
        }

        controller.trigger();
        wait(50, .loading);
        controller.cancel();
        controller.acceptBest();
        wait(250, .loading);
        controller.cancel();
        controller.trigger(isAuto: true);
        wait(1000, .hidden);
        controller.cancel();
      });
    });

    test('comes to the cursor, and the text gets the focus', () async {
      provide([item('foo')]);
      var asked = 0;
      editor.onDidAskForFocus.listen((_) => asked++);
      controller.trigger();
      expect(controller.model.activeTrigger?.isAuto, isFalse);
      expect(controller.model.activeTrigger?.hiddenKinds, isNull);
      expect(asked, 1);
      controller.cancel();
      controller.trigger(showsAllKinds: true);
      expect(controller.model.activeTrigger?.hiddenKinds, isEmpty);
      controller.cancel();
    });

    test('a listener can take the text away', () {
      provide([item('foo')]);
      var asked = 0;
      editor.onDidAskForFocus.listen((_) => asked++);
      controller.model.onDidTrigger.listen((_) => editor.setText(null));
      controller.trigger();
      expect(asked, 0);
    });

    test('is filtered to its end for what is no letter', () async {
      for (final (key, waits) in const [
        ('Z', true),
        ('0', true),
        ('_', true),
        ('ơ', true),
        ('(', false),
        ('`', false),
      ]) {
        create('', 1);
        provide([
          for (var i = 0; i < 100000; i++)
            item('a${key}b$i', range: const Range(1, 1, 1, 1)),
        ]);
        await trigger(isAuto: true);
        var shown = 0;
        controller.model.onDidSuggest.listen((_) => shown++);
        editor.type('a');
        expect(shown, 0);
        // Hears of it after the controller.
        final heard = editor.onWillType.listen(
          (_) => expect(shown, waits ? 0 : 1, reason: key),
        );
        editor.type(key);
        heard.dispose();
        controller.cancel();
      }
    });
  });

  group('the bar below the list', () {
    List<(String, String, bool)> actions() => [
      for (final (:label, :commandId, :isAtEnd) in controller.actions)
        (label, commandId, isAtEnd),
    ];
    const insert = ('Insert', 'acceptSelectedSuggestion', false);

    test('offers what can be done with the item', () async {
      expect(actions(), isEmpty);
      provide([item('foo')]);
      await trigger();
      expect(actions(), [insert]);

      create('fobar', 3);
      provide([item('foo')]);
      await trigger();
      expect(actions(), [
        insert,
        ('Replace', 'acceptAlternativeSelectedSuggestion', false),
      ]);

      create('fo', 3, .new(suggest: const .new(selectionMode: .never)));
      provide([item('foo')]);
      await trigger(isAuto: true);
      expect(actions(), [('Select', 'selectNextSuggestion', false)]);
    });

    test('offers more if there is more', () async {
      for (final (detail, documentation, canResolve, hasMore) in [
        ('foo', null, false, false),
        ('int', null, false, true),
        (null, const PlainText('more'), false, true),
        (null, null, true, true),
      ]) {
        create('fo', 3);
        provide([
          CompletionItem(
            label: 'foo',
            kind: .method,
            insertText: 'foo',
            detail: detail,
            documentation: documentation,
          ),
        ], canResolve ? (_, _) => null : null);
        await trigger();
        expect(actions(), [
          insert,
          if (hasMore) ('Show More', 'toggleSuggestionDetails', true),
        ]);
        if (documentation == null) continue;
        run('toggleSuggestionDetails');
        expect(actions().last.$1, 'Show Less');
      }
    });
  });

  group('taking an item', () {
    test('is one step to undo, with all cursors', () async {
      create('fo\nfo', 3);
      editor.selections = const [.new(1, 3, 1, 3), .new(2, 3, 2, 3)];
      provide([
        item('foo', edits: const [.new(.new(1, 1, 1, 1), 'import;\n')]),
      ]);
      await trigger();
      run('acceptSelectedSuggestion');
      expect(value(), 'import;\nfoo\nfoo');
      expect(said.last, "Accepting 'foo' made 1 additional edits");
      run('undo');
      expect(value(), 'fo\nfo');
    });

    test('what is changed after it is another step', () async {
      provide([item('foo', edits: const [])]);
      await trigger();
      run('acceptSelectedSuggestion');
      change();
      expect(value(), 'foo barx');
      run('undo');
      expect(value(), 'foo bar');
      run('undo');
      expect(value(), 'fo bar');
    });

    test('indents its lines as the text, unless it does not want to', () async {
      for (final (keeps, expected) in [
        (false, '  foo\n  bar'),
        (true, '  foo\nbar'),
      ]) {
        create('  f', 4);
        provide([
          CompletionItem(
            label: 'foo',
            kind: .method,
            insertText: 'foo\nbar',
            keepWhitespace: keeps,
          ),
        ]);
        await trigger();
        run('acceptSelectedSuggestion');
        expect(value(), expected);
      }
    });

    test('its edits move with what was typed since', () async {
      for (final (range, expected) in const [
        (Range(1, 4, 1, 5), 'foo ar\nbaz'),
        (Range(1, 4, 2, 2), 'foo az'),
        (Range(2, 1, 2, 2), 'foo bar\naz'),
      ]) {
        create('f bar\nbaz', 2);
        provide([
          item(
            'foo',
            edits: [
              .new(
                range.startLineNumber == 1
                    ? Range(
                        1,
                        3,
                        range.endLineNumber,
                        range.endColumn - 1 + (range.endLineNumber - 1),
                      )
                    : range,
                '',
              ),
            ],
          ),
        ]);
        await trigger();
        editor.type('o');
        run('acceptSelectedSuggestion');
        expect(value(), expected);
      }
    });

    test('a command can ask for the next list', () async {
      provide([
        item(
          'foo',
          command: const .new(
            id: SuggestController.triggerCommandId,
            title: '',
          ),
        ),
      ]);
      await trigger();
      final asked = <(bool, bool)>[];
      controller.model.onDidTrigger.listen(
        (it) => asked.add((it.isAuto, it.isRetrigger)),
      );
      run('acceptSelectedSuggestion');
      expect(asked, [(true, true)]);
      controller.cancel();
    });

    test('leaves nothing in the text, and no others to choose from', () async {
      final before = editor.text.getAllDecorations().length;
      provide([item('foo'), item('fob')]);
      await trigger();
      expect(editor.text.getAllDecorations().length, before + 1);
      controller.acceptSelected();
      expect(controller.hasAlternatives, isFalse);
      expect(editor.text.getAllDecorations().length, before);
    });

    test('a listener can end the editor of an item with edits', () async {
      provide([
        item(
          'foo',
          edits: const [.new(.new(1, 1, 1, 1), 'import;')],
          command: const .new(id: 'app', title: ''),
        ),
      ]);
      await trigger();
      final text = editor.text;
      controller.model.onDidCancel.listen((_) => editor.dispose());
      run('acceptSelectedSuggestion');
      expect(text.getValue(), 'fo bar');
      expect(commands, isEmpty);
    });

    test('a listener can end the editor', () async {
      provide([item('foo')]);
      await trigger();
      final text = editor.text;
      controller.model.onDidCancel.listen((_) => editor.dispose());
      run('acceptSelectedSuggestion');
      expect(text.getValue(), 'fo bar');
    });

    test('what is behind the cursor can go in the meantime', () async {
      for (final by in ['', 'o']) {
        create('f) bar', 2);
        // So that the list stays when the cursor goes over the bracket.
        editor.services.languageConfigurations.register(
          kPlaintextLanguageId,
          LanguageConfiguration(wordPattern: RegExp(r'[\w)]+')),
        );
        provide([item('foo)', range: const Range(1, 1, 1, 2))]);
        await trigger();
        editor.type('oo');
        run('cursorRight');
        editor.executeCommands('keyboard', [
          ReplaceCommand(const Range(1, 2, 1, 5), by),
        ]);
        expect(value(), 'f$by bar');
        expect(labels(), ['foo)']);
        run('acceptSelectedSuggestion');
        expect(value(), 'foo) bar');
      }
    });

    test(
      'what is behind the cursor stays if a change takes the item',
      () async {
        create('f) bar', 2);
        provide([item('foo', range: const Range(1, 1, 1, 2))]);
        await trigger();
        editor.type('o');
        late IDisposable listener;
        listener = editor.onDidChangeContent.listen((_) {
          listener.dispose();
          controller.acceptSelected();
        });
        run('undo');
        expect(value(), 'foo) bar');
      },
    );

    test('inserts or replaces', () async {
      for (final (mode, command, expected) in const [
        (SuggestInsertMode.insert, 'acceptSelectedSuggestion', 'foodbar'),
        (
          SuggestInsertMode.insert,
          'acceptAlternativeSelectedSuggestion',
          'food',
        ),
        (SuggestInsertMode.replace, 'acceptSelectedSuggestion', 'food'),
        (
          SuggestInsertMode.replace,
          'acceptAlternativeSelectedSuggestion',
          'foodbar',
        ),
      ]) {
        create('fobar', 3, .new(suggest: .new(insertMode: mode)));
        provide([item('food')]);
        await trigger();
        expect([
          for (final action in controller.actions) action.label,
        ], mode == .insert ? ['Insert', 'Replace'] : ['Replace', 'Insert']);
        run(command);
        expect(value(), expected);
      }
    });

    test('a commit character ends the item', () async {
      provide([
        item('foo', commitCharacters: ['(']),
      ]);
      await trigger();
      editor.type('(');
      expect(value(), 'foo() bar');
      expect(controller.isVisible, isFalse);

      create('fo', 3, .new(acceptSuggestionOnCommitCharacter: false));
      provide([
        item('foo', commitCharacters: ['(']),
      ]);
      await trigger();
      editor.type('(');
      expect(value(), 'fo()');
    });

    test('a commit character waits for the new list, or for a move', () async {
      for (final moves in [false, true]) {
        create('fo', 3);
        var asked = 0;
        provide([], null, () {
          if (asked++ > 0) return Completer<CompletionList?>().future;
          return CompletionList([
            item('foo1', commitCharacters: ['.']),
            item('foo2', commitCharacters: ['.']),
          ], isIncomplete: true);
        });
        await trigger(isAuto: true);
        editor.type('o');
        await pumpEventQueue();
        expect(asked, 2);
        expect(labels(), ['foo1', 'foo2']);
        if (moves) run('selectNextSuggestion');
        editor.type('.');
        expect(value(), moves ? 'foo2.' : 'foo.');
      }
    });

    test('a commit character needs the focus', () async {
      create(
        'f',
        2,
        .new(suggest: const .new(selectionMode: .whenTriggerCharacter)),
      );
      provide([
        item('foo', commitCharacters: ['(']),
      ]);
      await trigger(isAuto: true);
      expect(labels(), ['foo']);
      editor.type('(');
      expect(value(), 'f()');
    });

    test('runs a command of the editor or of the application', () async {
      provide([
        item(
          'foo',
          command: const .new(id: 'cursorLeft', title: ''),
        ),
      ]);
      await trigger();
      run('acceptSelectedSuggestion');
      expect(value(), 'foo bar');
      expect(editor.position, const Position(1, 3));
      expect(commands, isEmpty);

      create('ba', 3);
      provide([
        item(
          'bar',
          command: const .new(id: 'app', title: '', arguments: [1, 2]),
        ),
      ]);
      await trigger();
      run('acceptSelectedSuggestion');
      expect(commands.single.$1, 'app');
      expect(commands.single.$2, [1, 2]);
    });

    test('a command that fails does not lose the item', () async {
      final errors = <Object>[];
      final before = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
      addTearDown(() => errorHandler.unexpectedErrorHandler = before);
      provide([
        item(
          'foo',
          command: const .new(id: 'broken', title: ''),
        ),
      ]);
      await trigger();
      run('acceptSelectedSuggestion');
      expect(value(), 'foo bar');
      expect(errors, [isStateError]);
    });

    test('a snippet gets what was typed over, but not a whole file', () async {
      for (final (text, expected) in [
        ('a\nb', '  (a\n  b)'),
        ('x' * 51200, '  (${'x' * 51200})'),
        ('x' * 51201, '  ()'),
      ]) {
        create(text, 1);
        provide([
          item('log', insertText: r'  (${TM_SELECTED_TEXT})', isSnippet: true),
        ]);
        editor
          ..selection = .fromPositions(
            const Position(1, 1),
            editor.text.fullModelRange.endPosition,
          )
          ..type('l');
        await trigger();
        run('acceptSelectedSuggestion');
        expect(value() == expected, isTrue, reason: '${text.length}');
      }
    });

    test('a snippet gets what was typed over', () async {
      create('word', 1);
      provide([
        item('log', insertText: r'log(${TM_SELECTED_TEXT})', isSnippet: true),
      ]);
      editor
        ..selection = const Selection(1, 1, 1, 5)
        ..type('l');
      await trigger();
      editor.type('o');
      run('acceptSelectedSuggestion');
      expect(value(), 'log(word)');

      // That was the word before.
      editor.type(' l');
      await trigger();
      run('acceptSelectedSuggestion');
      expect(value(), 'log(word) log()');
    });

    test(
      'what came behind the cursor in the meantime stays or goes as before',
      () async {
        create('f)', 2);
        provide([item('foo()', range: const Range(1, 1, 1, 3))]);
        await trigger();
        editor.type('(');
        expect(value(), 'f()');
      },
    );
  });

  group('edits that come late', () {
    test('are dropped with the text, and hold on to nothing', () async {
      final answer = Completer<CompletionItem?>();
      CancellationToken? asked;
      provide([item('foo')], (_, token) {
        asked = token;
        return answer.future;
      });
      await trigger();
      run('acceptSelectedSuggestion');
      expect(value(), 'foo bar');
      final other = editor.services.createText('other');
      addTearDown(other.dispose);
      final text = editor.text;
      editor.setText(other);
      await pumpEventQueue();
      expect(asked!.isCancellationRequested, isTrue);
      answer.complete(
        item('foo', edits: const [.new(.new(1, 1, 1, 1), 'late')]),
      );
      await pumpEventQueue();
      expect(other.getValue(), 'other');
      expect(text.getValue(), 'foo bar');
      text.dispose();
    });

    test('are dropped when the text is set anew', () async {
      final answer = Completer<CompletionItem?>();
      provide([item('foo')], (_, _) => answer.future);
      await trigger();
      run('acceptSelectedSuggestion');
      editor.text.setValue('new');
      answer.complete(
        item('foo', edits: const [.new(.new(1, 1, 1, 1), 'late')]),
      );
      await pumpEventQueue();
      expect(value(), 'new');
    });

    test('a provider that never answers does not hold up the next', () async {
      provide([item('foo')], (_, _) => Completer<CompletionItem?>().future);
      await trigger();
      run('acceptSelectedSuggestion');
      editor.type(' fo');
      await trigger();
      run('acceptSelectedSuggestion');
      expect(value(), 'foo foo bar');
      controller.dispose();
      await pumpEventQueue();
    });
  });

  group('edits that come after the item', () {
    Future<Completer<CompletionItem?>> accept() async {
      final answer = Completer<CompletionItem?>();
      provide([item('foo')], (_, _) => answer.future);
      await trigger();
      run('acceptSelectedSuggestion');
      return answer;
    }

    Future<void> complete(Completer<CompletionItem?> answer) async {
      answer.complete(item('foo', edits: const [.new(.new(1, 1, 1, 1), 'a;')]));
      await pumpEventQueue();
    }

    void expectUndo(List<String> steps) {
      for (final step in steps) {
        run('undo');
        expect(value(), step);
      }
    }

    test('are one step with it', () async {
      await complete(await accept());
      change();
      expect(value(), 'a;foo barx');
      expectUndo(['a;foo bar', 'fo bar']);
    });

    test('are a step of their own if the user has typed', () async {
      final answer = await accept();
      editor.type('x');
      await complete(answer);
      editor.type('y');
      expect(value(), 'a;fooxy bar');
      expectUndo(['a;foox bar', 'foox bar', 'foo bar', 'fo bar']);
    });

    test('what is typed after a commit character belongs to it', () async {
      provide([
        item('foo', commitCharacters: ['.']),
      ], (_, _) => Completer<CompletionItem?>().future);
      await trigger();
      editor
        ..type('.')
        ..type('x');
      expect(value(), 'foo.x bar');
      expectUndo(['foo bar', 'fo bar']);
      controller.dispose();
    });

    test('with a commit character they end no step', () async {
      final answer = Completer<CompletionItem?>();
      provide([
        item('foo', commitCharacters: ['.']),
      ], (_, _) => answer.future);
      await trigger();
      editor.type('.');
      await complete(answer);
      change();
      expect(value(), 'a;foo. barx');
      expectUndo(['foo bar', 'fo bar']);
    });
  });

  group('Tab without a list', () {
    setUp(() => create('fo bar', 3, .new(tabCompletion: .on)));

    test('completes the word, and then puts the others there', () async {
      provide([item('foo'), item('fob'), item('food')]);
      expect(commandOf(const KeyPress(.tab)), 'insertBestCompletion');
      run('insertBestCompletion');
      await pumpEventQueue();
      expect(value(), 'fob bar');
      expect(controller.isVisible, isFalse);
      expect(commandOf(const KeyPress(.tab)), 'insertNextSuggestion');
      expect(
        commandOf(const KeyPress(.tab, shift: true)),
        'insertPrevSuggestion',
      );
      run('insertNextSuggestion');
      expect(value(), 'foo bar');
      run('insertPrevSuggestion');
      expect(value(), 'fob bar');
      run('cursorLeft');
      expect(controller.hasAlternatives, isFalse);
    });

    test('ends no step, and neither does the next item', () async {
      for (final hasNext in [false, true]) {
        create('fo bar', 3, .new(tabCompletion: .on));
        provide([
          item('foo', edits: hasNext ? null : const []),
          if (hasNext) item('fob'),
        ]);
        run('insertBestCompletion');
        await pumpEventQueue();
        if (hasNext) run('insertNextSuggestion');
        change();
        expect(value(), 'foo barx');
        run('undo');
        expect(value(), 'fo bar');
      }
    });

    test('in an editor without snippets too', () {
      editor = createWholeEditor(
        'fo',
        options: .new(tabCompletion: .on),
        services: createTestServices(
          contributions: const [SuggestController.contribution],
        ),
      );
      expect(SuggestController.of(editor)!.completesWithTab, isTrue);
    });

    test('another text ends it', () async {
      provide([item('foo'), item('fob')]);
      run('insertBestCompletion');
      await pumpEventQueue();
      expect(controller.hasAlternatives, isTrue);
      final other = editor.services.createText('bar');
      final text = editor.text;
      addTearDown(other.dispose);
      editor.setText(other);
      expect(controller.hasAlternatives, isFalse);
      text.dispose();
    });

    test('the edits of an item that is gone never come', () async {
      final answers = <String, Completer<CompletionItem?>>{};
      provide([item('fob'), item('fod'), item('foo')], (item, _) {
        return (answers[item.label] = Completer()).future;
      });
      run('insertBestCompletion');
      await pumpEventQueue();
      run('insertNextSuggestion');
      expect(value(), 'fod bar');
      run('insertNextSuggestion');
      expect(value(), 'foo bar');
      for (final name in ['fob', 'fod']) {
        answers[name]!.complete(
          item(name, edits: const [.new(.new(1, 1, 1, 1), 'import;')]),
        );
      }
      await pumpEventQueue();
      expect(value(), 'foo bar');
      expect(answers, hasLength(3));
    });

    test('a change by somebody else ends it', () async {
      provide([item('foo'), item('fob')]);
      run('insertBestCompletion');
      await pumpEventQueue();
      expect(controller.hasAlternatives, isTrue);
      editor.text.applyEdits([
        const SingleEditOperation(range: Range(1, 7, 1, 8), text: 'z'),
      ]);
      expect(value(), 'fob baz');
      expect(controller.hasAlternatives, isFalse);
      controller.acceptNextAlternative();
      expect(value(), 'fob baz');
    });

    test('is a Tab if nothing fits', () async {
      provide([item('other')]);
      run('insertBestCompletion');
      await pumpEventQueue();
      expect(value(), 'fo   bar');
      expect(controller.model.activeTrigger, isNull);

      create('foo', 4, .new(tabCompletion: .on));
      provide([item('foo')]);
      run('insertBestCompletion', {'fallback': 'cursorLeft'});
      await pumpEventQueue();
      expect(value(), 'foo');
      expect(editor.position, const Position(1, 3));
    });

    test('is a Tab if nobody knows the language', () async {
      controller.acceptBest();
      await pumpEventQueue();
      expect(value(), 'fo   bar');
    });

    test('does nothing after the user has gone on', () async {
      final answer = Completer<CompletionList?>();
      features.completion.register(
        const LanguageFilter(language: '*'),
        TestProvider((_, _, _, _) => answer.future),
      );
      run('insertBestCompletion');
      editor.type('x');
      answer.complete(CompletionList([item('foo')]));
      await pumpEventQueue();
      expect(value(), 'fox bar');
      // Upstream says "Loading..." until something else happens.
      expect(controller.model.activeTrigger, isNull);
      expect(controller.isVisible, isFalse);
    });

    test('is for the end of a word', () {
      provide([item('foo')]);
      expect(controller.isAtEndOfWord, isTrue);
      editor.position = const Position(1, 2);
      expect(controller.isAtEndOfWord, isFalse);
      expect(commandOf(const KeyPress(.tab)), 'tab');
      editor.position = const Position(1, 3);
      editor.updateOptions(.new(tabCompletion: .off));
      expect(commandOf(const KeyPress(.tab)), 'tab');
    });
  });

  test('the editor without the focus has no list', () async {
    provide([item('foo')]);
    await trigger();
    expect(controller.isVisible, isTrue);
    editor.viewModel.hasWidgetFocus = false;
    expect(controller.isVisible, isFalse);
    expect(controller.model.activeTrigger, isNull);
  });

  test('what was taken before is the first choice', () async {
    create('fo', 3, .new(suggestSelection: .recentlyUsed));
    provide([item('foo'), item('fob')]);
    await trigger();
    run('selectNextSuggestion');
    run('acceptSelectedSuggestion');
    editor
      ..position = const Position(1, 1)
      ..type('\n')
      ..position = const Position(1, 1)
      ..type('fo');
    await trigger();
    expect(labels(), ['fob', 'foo']);
    expect(focused(), 'foo');
  });
}

class _CountedList(super.suggestions, final void Function() _onDispose)
    extends CompletionList {
  @override
  void dispose() => _onDispose();
}
