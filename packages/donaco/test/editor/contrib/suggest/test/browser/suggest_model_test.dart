import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_model.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';
import '../../../../test/common/test_tokenization_support.dart';
import 'suggest_items.dart';

/// What was shown at the time of an event.
typedef _Shown = ({
  SuggestTrigger trigger,
  bool isFrozen,
  List<String> labels,
  List<SuggestItem> items,
  int incomplete,
});

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  const selector = LanguageFilter(scheme: 'test');
  late LanguageFeatures features;
  setUp(() => features = LanguageFeatures());

  CodeEditor createEditor([
    String text = 'abc def',
    EditorOptions? options,
    EditorServices? services,
  ]) {
    services ??= createTestServices(
      languageFeatures: features,
      contributions: const [SnippetController.contribution],
    );
    return createWholeEditor(
      '',
      services: services,
      options: options,
      model: services.createText(
        text,
        uri: ResourceUri.parse('test:somefile.ttt'),
      ),
    )..viewModel.hasWidgetFocus = true;
  }

  SuggestModel createModel(CodeEditor editor) {
    final model = SuggestModel(editor);
    addTearDown(model.dispose);
    return model;
  }

  Future<_Shown> suggested(SuggestModel model, void Function() action) {
    final result = Completer<_Shown>();
    late final IDisposable listener;
    listener = model.onDidSuggest.listen((event) {
      listener.dispose();
      result.complete((
        trigger: event.trigger,
        isFrozen: event.isFrozen,
        labels: event.list.items.labels,
        items: [...event.list.items],
        incomplete: event.list.incompleteProviders.length,
      ));
    });
    action();
    return result.future.timeout(const Duration(seconds: 5));
  }

  Future<bool> cancelled(SuggestModel model, void Function() action) {
    final result = Completer<bool>();
    late final IDisposable listener;
    listener = model.onDidCancel.listen((event) {
      listener.dispose();
      result.complete(event.isRetrigger);
    });
    action();
    return result.future.timeout(const Duration(seconds: 5));
  }

  Range wordUntil(ITextModel text, Position position) {
    final word = text.getWordUntilPosition(position);
    return Range(
      position.lineNumber,
      word.startColumn,
      position.lineNumber,
      word.endColumn,
    );
  }

  Range lineUntil(Position position) =>
      Range(position.lineNumber, 1, position.lineNumber, position.column);

  CompletionItem item(
    String label, {
    Range? range,
    CompletionItemKind kind = .property,
    String? insertText,
    String? sortText,
  }) => CompletionItem(
    label: label,
    kind: kind,
    insertText: insertText ?? label,
    range: range,
    sortText: sortText,
  );

  TestProvider alwaysEmpty() =>
      TestProvider((_, _, _, _) => CompletionList(const []));

  /// It has the word in front of the cursor.
  TestProvider alwaysSomething() => TestProvider(
    (text, position, _, _) => CompletionList([
      item(
        text.getWordUntilPosition(position).word,
        insertText: 'foofoo',
        range: wordUntil(text, position),
      ),
    ]),
  );

  void register(ICompletionItemProvider provider) =>
      features.completion.register(selector, provider);

  void setText(CodeEditor editor, String text, Position position) {
    editor.text.setValue(text);
    editor.position = position;
  }

  group('SuggestModel - Context', () {
    void check(CodeEditor editor, int offset, {required bool expected}) {
      editor.position = editor.text.getPositionAt(offset);
      expect(canSuggestByItself(editor), expected, reason: 'at $offset');
    }

    test('Context - shouldAutoTrigger', () {
      final editor = createEditor(
        'Das Pferd frisst keinen Gurkensalat - Philipp Reis 1861.\n'
        "Wer hat's erfunden?",
      );
      // end of word, Das|
      check(editor, 3, expected: true);
      // no word Das |
      check(editor, 4, expected: false);
      // typing a single character before a word: D|as
      check(editor, 1, expected: true);
      // number, 1861|
      check(editor, 55, expected: false);
    });

    test('shouldAutoTrigger at embedded language boundaries', () {
      final services = createTestServices();
      for (final id in ['outerMode', 'innerMode']) {
        services.languages.registerLanguage(LanguageExtensionPoint(id: id));
        services.languageConfigurations.register(
          id,
          const LanguageConfiguration(),
        );
      }
      final codec = services.languages.languageIdCodec;
      final registration = tokenizationRegistry.register(
        'outerMode',
        TestTokenizationSupport((line, state) {
          final tokens = <int>[];
          String? last;
          for (var i = 0; i < line.length; i++) {
            final language = line[i] == 'x' ? 'innerMode' : 'outerMode';
            if (language == last) continue;
            last = language;
            tokens.addAll([i, codec.encodeLanguageId(language).value]);
          }
          return (tokens: tokens, endState: state);
        }),
      );
      addTearDown(registration.dispose);
      final editor = createWholeEditor(
        'a<xx>a<x>',
        services: services,
        language: 'outerMode',
      );
      check(editor, 1, expected: true); // a|<x
      check(editor, 2, expected: false); // a<|x
      check(editor, 3, expected: true); // a<x|x
      check(editor, 4, expected: true); // a<xx|>
      check(editor, 5, expected: false); // a<xx>|a
      check(editor, 6, expected: true); // a<xx>a|<
      check(editor, 8, expected: true); // a<xx>a<x|>
    });
  });

  group('SuggestModel - TriggerAndCancelOracle', () {
    test('events - cancel/trigger', () async {
      final model = createModel(createEditor());
      final triggers = <bool>[];
      final cancels = <bool>[];
      model
        ..onDidTrigger.listen((event) => triggers.add(event.isAuto))
        ..onDidCancel.listen((event) => cancels.add(event.isRetrigger))
        ..trigger(const SuggestTrigger(isAuto: true))
        ..cancel()
        ..trigger(const SuggestTrigger(isAuto: true))
        ..trigger(const SuggestTrigger(isAuto: false));
      expect(triggers, [true, true, false]);
      expect(cancels, [false, false]);
    });

    test('events - suggest/empty', () async {
      register(alwaysEmpty());
      final model = createModel(createEditor());
      expect(
        await cancelled(
          model,
          () => model.trigger(const SuggestTrigger(isAuto: true)),
        ),
        isFalse,
      );
      final shown = await suggested(
        model,
        () => model.trigger(const SuggestTrigger(isAuto: false)),
      );
      expect(shown.trigger.isAuto, isFalse);
      expect(shown.isFrozen, isFalse);
      expect(shown.labels, isEmpty);
    });

    test('trigger - on type', () async {
      final provider = alwaysSomething();
      register(provider);
      final editor = createEditor();
      final shown = await suggested(
        createModel(editor),
        () => editor
          ..position = const Position(1, 4)
          ..type('d'),
      );
      expect(shown.trigger.isAuto, isTrue);
      expect(shown.items.single.provider, same(provider));
    });

    test('#17400: Keep filtering suggestModel.ts after space', () async {
      register(
        TestProvider(
          (text, position, _, _) => CompletionList([
            item('My Table', range: wordUntil(text, position)),
          ]),
        ),
      );
      final editor = createEditor('');
      final model = createModel(editor);
      // make sure the list starts here!
      await suggested(
        model,
        () => model.trigger(const SuggestTrigger(isAuto: true)),
      );
      for (final (column, typed) in [(1, 'My'), (3, ' ')]) {
        final shown = await suggested(
          model,
          () => editor
            ..position = Position(1, column)
            ..type(typed),
        );
        expect(shown.trigger.isAuto, isTrue);
        expect(shown.labels, ['My Table']);
      }
    });

    test(
      '#21484: Trigger character always force a new completion session',
      () async {
        register(
          TestProvider(
            (_, position, _, _) =>
                CompletionList([item('foo.bar', range: lineUntil(position))]),
          ),
        );
        register(
          TestProvider(
            triggerCharacters: ['.'],
            (text, position, _, _) => CompletionList([
              item(
                'boom',
                range: .fromPositions(
                  position.delta(
                    0,
                    text.getLineContent(position.lineNumber)[position.column -
                                2] ==
                            '.'
                        ? 0
                        : -1,
                  ),
                  position,
                ),
              ),
            ]),
          ),
        );
        final editor = createEditor('');
        final model = createModel(editor);
        var shown = await suggested(model, () => editor.type('foo'));
        expect(shown.trigger.isAuto, isTrue);
        expect(shown.labels, ['foo.bar']);

        // SYNC
        shown = await suggested(model, () => editor.type('.'));
        expect(shown.trigger.isAuto, isTrue);
        expect(shown.labels, ['foo.bar']);

        // ASYNC: triggered by the trigger character typing (see above)
        shown = await suggested(model, () {});
        expect(shown.trigger.isAuto, isTrue);
        expect(shown.labels, ['foo.bar', 'boom']);
      },
    );

    for (final (part, typed) in [('1/2', '+'), ('2/2', ' ')]) {
      test(
        "Intellisense Completion doesn't respect space after equal sign (.html file), #29353 [$part]",
        () async {
          register(alwaysSomething());
          final editor = createEditor();
          setText(editor, 'fo', const Position(1, 3));
          final model = createModel(editor);
          final shown = await suggested(
            model,
            () => model.trigger(const SuggestTrigger(isAuto: false)),
          );
          expect(shown.trigger.isAuto, isFalse);
          expect(shown.isFrozen, isFalse);
          expect(shown.labels, hasLength(1));
          expect(await cancelled(model, () => editor.type(typed)), isFalse);
        },
      );
    }

    for (final (part, label) in [('1/2', 'foo'), ('2/2', 'foo;')]) {
      test(
        'Incomplete suggestion results cause re-triggering when typing w/o further context, #28400 ($part)',
        () async {
          register(
            TestProvider(
              (_, position, _, _) => CompletionList([
                item(label, insertText: 'foo', range: lineUntil(position)),
              ], isIncomplete: true),
            ),
          );
          final editor = createEditor();
          setText(editor, 'foo', const Position(1, 4));
          final model = createModel(editor);
          var shown = await suggested(
            model,
            () => model.trigger(const SuggestTrigger(isAuto: false)),
          );
          expect(shown.trigger.isAuto, isFalse);
          expect(shown.incomplete, 1);
          expect(shown.labels, hasLength(1));

          if (label == 'foo') {
            expect(await cancelled(model, () => editor.type(';')), isFalse);
            return;
          }
          // while we cancel incrementally enriching the set of
          // completions we still filter against those that we have
          // until now
          shown = await suggested(model, () => editor.type(';'));
          expect(shown.trigger.isAuto, isFalse);
          expect(shown.incomplete, 1);
          expect(shown.labels, hasLength(1));
        },
      );
    }

    test('Trigger character is provided in suggest context', () async {
      CompletionContext? asked;
      register(
        TestProvider(triggerCharacters: ['.'], (_, position, context, _) {
          asked = context;
          return CompletionList([item('foo.bar', range: lineUntil(position))]);
        }),
      );
      final editor = createEditor('');
      await suggested(createModel(editor), () => editor.type('foo.'));
      expect(asked?.triggerKind, CompletionTriggerKind.triggerCharacter);
      expect(asked?.triggerCharacter, '.');
    });

    test('Mac press and hold accent character insertion does not update suggestions, #35269', () async {
      register(
        TestProvider(
          (_, position, _, _) => CompletionList([
            item('abc', range: lineUntil(position)),
            item('äbc', range: lineUntil(position)),
          ], isIncomplete: true),
        ),
      );
      final editor = createEditor('');
      final model = createModel(editor);
      expect((await suggested(model, () => editor.type('a'))).labels, ['abc']);
      // suggest model changed to äbc
      final shown = await suggested(
        model,
        () => editor.executeEdits('test', [
          const .replace(Range(1, 1, 1, 2), 'ä'),
        ]),
      );
      expect(shown.labels, ['äbc']);
    });

    test(
      'Backspace should not always cancel code completion, #36491',
      () async {
        final provider = alwaysSomething();
        register(provider);
        final editor = createEditor();
        final model = createModel(editor);
        var shown = await suggested(
          model,
          () => editor
            ..position = const Position(1, 4)
            ..type('d'),
        );
        expect(shown.trigger.isAuto, isTrue);
        expect(shown.items.single.provider, same(provider));

        shown = await suggested(model, () => editor.runCommand('deleteLeft'));
        expect(shown.trigger.isAuto, isTrue);
        expect(shown.items.single.provider, same(provider));
      },
    );

    test('Text changes for completion CodeAction are affected by the completion #39893', () async {
      register(
        TestProvider(
          (_, position, _, _) => CompletionList([
            CompletionItem(
              label: 'bar',
              kind: .property,
              insertText: 'bar',
              range: .fromPositions(position.delta(0, -2), position),
              additionalTextEdits: const [
                TextReplacement(Range(1, 17, 1, 17), ', bar'),
              ],
            ),
          ], isIncomplete: true),
        ),
      );
      final editor = createEditor(
        'ba; import { foo } from "./b"',
        null,
        createTestServices(
          languageFeatures: features,
          contributions: const [
            SnippetController.contribution,
            SuggestController.contribution,
          ],
        ),
      )..position = const Position(1, 3);
      final controller = SuggestController.of(editor)!;
      final shown = await suggested(
        controller.model,
        () => controller.model.trigger(const SuggestTrigger(isAuto: false)),
      );
      expect(shown.labels, ['bar']);
      controller.list.select(0);
      expect(editor.text.getValue(), 'bar; import { foo, bar } from "./b"');
    });

    test('Completion unexpectedly triggers on second keypress of an edit group in a snippet #43523', () async {
      final provider = alwaysSomething();
      register(provider);
      final editor = createEditor('d');
      final shown = await suggested(
        createModel(editor),
        () => editor
          ..selection = const Selection(1, 1, 1, 2)
          ..type('e'),
      );
      expect(shown.trigger.isAuto, isTrue);
      expect(shown.items.single.provider, same(provider));
    });

    test('Fails to render completion details #47988', () async {
      final disposals = {'a': 0, 'z': 0};
      for (final (label, sortText) in [
        ('CompleteNot', 'a'),
        ('Complete', 'z'),
      ]) {
        register(
          TestProvider(
            (text, position, _, _) => _List(
              [
                item(
                  label,
                  kind: .folder,
                  sortText: sortText,
                  range: wordUntil(text, position),
                ),
              ],
              isIncomplete: sortText == 'a',
              onDispose: () => disposals[sortText] = disposals[sortText]! + 1,
            ),
            resolve: sortText == 'a' ? null : (item, _) => item,
          ),
        );
      }
      final editor = createEditor('');
      final model = createModel(editor);
      var shown = await suggested(model, () => editor.type('c'));
      expect(shown.trigger.isAuto, isTrue);
      expect(shown.labels, hasLength(2));
      expect(disposals, {'a': 0, 'z': 0});

      shown = await suggested(model, () => editor.type('o'));
      expect(shown.trigger.isAuto, isTrue);
      expect(shown.labels, hasLength(2));

      // clean up
      model.clear();
      // provide got called two times!
      expect(disposals, {'a': 2, 'z': 1});
    });

    test('Trigger (full) completions when (incomplete) completions are already active #99504', () async {
      var countA = 0;
      var countB = 0;
      register(
        TestProvider((_, position, _, _) {
          countA++;
          return CompletionList([
            item('Z aaa', kind: .classType, range: lineUntil(position)),
          ]);
        }),
      );
      register(
        TestProvider((text, position, _, _) {
          countB++;
          return text.getWordUntilPosition(position).word.startsWith('a')
              ? CompletionList([
                  item('aaa', kind: .folder, range: wordUntil(text, position)),
                ])
              : null;
        }),
      );
      final editor = createEditor('');
      final model = createModel(editor);
      var shown = await suggested(model, () => editor.type('Z'));
      expect(shown.trigger.isAuto, isTrue);
      expect(shown.labels, ['Z aaa']);

      // started another word: Z a|
      // item should be: Z aaa, aaa
      shown = await suggested(model, () => editor.type(' a'));
      expect(shown.trigger.isAuto, isTrue);
      expect(shown.labels, ['Z aaa', 'aaa']);
      // should we keep the suggestions from the "active" provider?, Yes! See: #106573
      expect(countA, 1);
      expect(countB, 2);
    });

    test('registerCompletionItemProvider with letters as trigger characters block other completion items to show up #127815', () async {
      for (final (insertText, characters) in [
        ('WordTriggerA', <String>[]),
        ('AutoTriggerA', ['a', '.']),
      ]) {
        register(
          TestProvider(
            triggerCharacters: characters,
            (_, position, _, _) => CompletionList([
              item(
                'AAAA',
                kind: .classType,
                insertText: insertText,
                range: .fromPositions(position),
              ),
            ]),
          ),
        );
      }
      final editor = createEditor('');
      final model = createModel(editor);
      var shown = await suggested(model, () => editor.type('.'));
      expect(shown.trigger.isAuto, isTrue);
      expect(shown.labels, hasLength(1));

      shown = await suggested(model, () {
        setText(editor, '', const Position(1, 1));
        editor.type('a');
      });
      expect(shown.trigger.isAuto, isTrue);
      expect(shown.labels, hasLength(2));
    });

    test('Unexpected suggest scoring #167242', () async {
      // word-based
      features.completion.register(
        const LanguageFilter(language: '*'),
        TestProvider(
          (text, position, _, _) => CompletionList([
            item('pull', kind: .text, range: wordUntil(text, position)),
          ]),
        ),
      );
      // JSON-based
      register(
        TestProvider(
          (_, position, _, _) => CompletionList([
            item('git.pull', kind: .classType, range: lineUntil(position)),
          ]),
        ),
      );
      final editor = createEditor('gi')..position = const Position(1, 3);
      final model = createModel(editor);
      var shown = await suggested(model, () => editor.type('t'));
      expect(shown.trigger.isAuto, isTrue);
      expect(shown.labels, ['git.pull']);

      editor.type('.');
      shown = await suggested(model, () => editor.type('p'));
      expect(shown.trigger.isAuto, isTrue);
      expect(shown.labels, ['git.pull']);
    });

    test('Completion list closes unexpectedly when typing a digit after a word separator #169390', () async {
      final requests = [0, 0];
      register(
        TestProvider((_, position, _, _) {
          requests[0]++;
          return CompletionList([
            for (final label in ['foo-20', 'foo-hello'])
              item(label, kind: .text, range: lineUntil(position)),
          ]);
        }),
      );
      register(
        TestProvider(triggerCharacters: ['2'], (_, position, context, _) {
          requests[1]++;
          return context.triggerKind == .triggerCharacter
              ? CompletionList([
                  item('foo-210', kind: .classType, range: lineUntil(position)),
                ])
              : null;
        }),
      );
      final editor = createEditor('foo')..position = const Position(1, 4);
      final model = createModel(editor);
      var shown = await suggested(
        model,
        () => model.trigger(const SuggestTrigger(isAuto: false)),
      );
      expect(shown.trigger.isAuto, isFalse);
      expect(shown.labels, ['foo-20', 'foo-hello']);

      editor.type('-');
      shown = await suggested(model, () => editor.type('2'));
      expect(shown.trigger.isAuto, isTrue);
      expect(shown.labels, ['foo-20', 'foo-210']);
      expect(requests, [1, 2]);
    });

    test('Set refilter-flag, keep triggerKind', () async {
      register(
        TestProvider(triggerCharacters: ['.'], (text, position, _, _) {
          final word = text.getWordUntilPosition(position).word;
          return CompletionList([
            item(
              word.isEmpty ? 'hello' : word,
              insertText: 'foofoo',
              range: wordUntil(text, position),
            ),
          ]);
        }),
      );
      final editor = createEditor('foo')..position = const Position(1, 4);
      final model = createModel(editor);
      for (final (typed, character, kind, isRefilter) in [
        ('o', null, CompletionTriggerKind.invoke, false),
        ('.', '.', CompletionTriggerKind.triggerCharacter, false),
        ('h', '.', CompletionTriggerKind.triggerCharacter, true),
      ]) {
        final shown = await suggested(model, () => editor.type(typed));
        expect(shown.trigger.isAuto, isTrue);
        expect(shown.trigger.character, character);
        expect(shown.trigger.kind, kind);
        expect(shown.trigger.isRefilter, isRefilter);
        expect(shown.labels, hasLength(1));
      }
    });

    test('Snippets gone from IntelliSense #173244', () async {
      features.snippetCompletion = TestProvider(
        (text, position, _, _) => CompletionList([
          item('log', kind: .snippet, range: wordUntil(text, position)),
        ]),
      );
      register(
        TestProvider(
          triggerCharacters: ['.'],
          (text, position, _, _) => CompletionList([
            item('locals', range: wordUntil(text, position)),
          ], isIncomplete: true),
        ),
      );
      final editor = createEditor('');
      final model = createModel(editor);
      for (final (typed, kind) in [
        ('l', CompletionTriggerKind.invoke),
        ('o', CompletionTriggerKind.triggerForIncompleteCompletions),
      ]) {
        final shown = await suggested(model, () => editor.type(typed));
        expect(shown.trigger.isAuto, isTrue);
        expect(shown.trigger.character, isNull);
        expect(shown.trigger.kind, kind);
        expect(shown.labels, ['locals', 'log']);
      }
    });

    test('offWhenInlineCompletions - allows quick suggest when no inline provider exists', () async {
      register(alwaysSomething());
      final editor = createEditor(
        'abc def',
        EditorOptions(
          quickSuggestions: const EditorQuickSuggestionsOptions(
            comments: .off,
            strings: .off,
            other: .offWhenInlineCompletions,
          ),
        ),
      );
      final shown = await suggested(
        createModel(editor),
        () => editor
          ..position = const Position(1, 4)
          ..type('d'),
      );
      expect(shown.trigger.isAuto, isTrue);
      expect(shown.labels, hasLength(1));
    });

    test(
      'string shorthand - "off" disables quick suggestions for all token types',
      () async {
        register(alwaysSomething());
        final editor = createEditor(
          'abc def',
          EditorOptions.fromJson({'quickSuggestions': 'off'}),
        );
        createModel(editor).onDidSuggest
            .listen((_) => fail('Nobody wants suggestions'));
        editor
          ..position = const Position(1, 4)
          ..type('d');
        await Future<void>.delayed(const Duration(milliseconds: 200));
      },
    );
  });

  group('reopenOnDelete', () {
    /// Suggests `abc` and `index` for the word at the cursor, triggered by `@`, and asks
    /// to be queried again as the user types, as the file mentions of the chat input do.
    TestProvider mentions() => TestProvider(
      triggerCharacters: ['@'],
      (text, position, _, _) => CompletionList([
        for (final label in ['abc', 'index'])
          item(label, range: wordUntil(text, position)),
      ], isIncomplete: true),
    );

    /// Types the keys into an empty editor, and records what suggestions show after each
    /// of them, or that they closed.
    Future<List<String>> record(
      List<String> keys, {
      bool reopenOnDelete = true,
      bool quickSuggestions = false,
    }) async {
      final editor = createEditor(
        '',
        EditorOptions(
          quickSuggestions: .all(quickSuggestions ? .on : .off),
          quickSuggestionsDelay: 0,
          suggest: EditorSuggestOptions(reopenOnDelete: reopenOnDelete),
        ),
      );
      final model = createModel(editor);
      final transcript = <String>[];
      model
        ..onDidSuggest.listen(
          (event) => transcript.add(
            '${editor.text.getValue()}: ${event.list.items.labels.join(', ')}',
          ),
        )
        ..onDidCancel.listen((event) {
          if (!event.isRetrigger) {
            transcript.add('${editor.text.getValue()}: closed');
          }
        });
      for (final key in keys) {
        switch (key) {
          case 'Backspace':
            editor.runCommand('deleteLeft');
          case 'Left':
            editor.runCommand('cursorLeft', source: 'keyboard');
          case 'Right':
            editor.runCommand('cursorRight', source: 'keyboard');
          case 'Escape':
            model.cancel();
          case 'TurnOffReopenOnDelete':
            editor.updateOptions(
              EditorOptions(suggest: const EditorSuggestOptions()),
            );
          default:
            editor.type(key);
        }
        await pumpEventQueue();
      }
      return transcript;
    }

    test('reopenOnDelete brings back suggestions on Backspace', () async {
      register(mentions());
      const afterCharacter = ['@', 'i', 'q', 'Backspace', 'Backspace'];
      const afterLetter = ['i', 'q', 'Backspace'];
      expect(await record(afterCharacter, reopenOnDelete: false), [
        '@: abc, index',
        '@i: index',
        '@iq: closed',
      ]);
      expect(
        await record(
          afterLetter,
          reopenOnDelete: false,
          quickSuggestions: true,
        ),
        ['i: index', 'iq: closed'],
      );
      // Backspace after nothing matched does what it does while suggestions show, and
      // Backspace back to the trigger character retriggers it rather than closing
      // suggestions
      expect(await record(afterCharacter), [
        '@: abc, index',
        '@i: index',
        '@iq: closed',
        '@i: index',
        '@: abc, index',
      ]);
      expect(await record(afterLetter, quickSuggestions: true), [
        'i: index',
        'iq: closed',
        'i: index',
      ]);
    });

    test('reopenOnDelete does not bring back suggestions after Escape, cursor keys, typing past the text, or turning it off', () async {
      register(mentions());
      const both = ['@: abc, index', '@i: index'];
      expect(await record(['@', 'i', 'Escape', 'Backspace']), [
        ...both,
        '@i: closed',
      ]);
      expect(await record(['@', 'i', 'q', 'Left', 'Right', 'Backspace']), [
        ...both,
        '@iq: closed',
      ]);
      expect(await record(['@', 'q', ' ', 'a', 'b', 'Backspace']), [
        '@: abc, index',
        '@q: closed',
      ]);
      expect(await record(['@', 'i', 'Left']), [...both, '@i: closed']);
      expect(
        await record(['@', 'i', 'q', 'TurnOffReopenOnDelete', 'Backspace']),
        [...both, '@iq: closed'],
      );
    });

    test('reopenOnDelete brings back only suggestions that showed, from the providers that they came from', () async {
      // Trigger characters with nothing to suggest in plain text, such as the space of
      // the agent host's commands, and a provider of words without trigger characters,
      // such as the word-based one
      register(
        TestProvider(
          triggerCharacters: [' ', '.'],
          (_, _, _, _) => CompletionList(const []),
        ),
      );
      register(
        TestProvider(
          (text, position, _, _) => CompletionList([
            for (final label in ['these', 'item'])
              item(label, kind: .text, range: wordUntil(text, position)),
          ]),
        ),
      );
      register(mentions());
      const deletes = ['Backspace', 'Backspace', 'Backspace'];
      expect(await record(['t', 'e', 'x', 't', ' ', ...deletes]), [
        'text : closed',
      ]);
      expect(await record(['t', 'e', 'x', 't', '.', ...deletes]), [
        'text.: closed',
      ]);
      expect(await record(['@', 'i', 'q', 'x', 'Backspace', 'Backspace']), [
        // the first Backspace finds nothing either, and the word provider never joins
        // the mentions
        '@: abc, index',
        '@i: index',
        '@iq: closed',
        '@iq: closed',
        '@i: index',
      ]);
    });

    test('reopenOnDelete brings back suggestions that another trigger character added to', () async {
      // `foo.bar` still matches after typing `.`, so it keeps showing while `.` adds the
      // suggestions of another provider
      for (final (character, label) in [('@', 'foo.bar'), ('.', 'bar')]) {
        register(
          TestProvider(
            triggerCharacters: [character],
            (text, position, _, _) =>
                CompletionList([item(label, range: wordUntil(text, position))]),
          ),
        );
      }
      expect(await record(['@', 'f', '.', 'b', 'q', 'Backspace']), [
        '@: foo.bar',
        '@f: foo.bar',
        '@f.: foo.bar',
        '@f.: foo.bar, bar',
        '@f.b: foo.bar, bar',
        '@f.bq: closed',
        '@f.b: bar, foo.bar',
      ]);
    });
  });
}

class _List(
  super.suggestions, {
  super.isIncomplete,
  required final void Function() _onDispose,
}) extends CompletionList {
  @override
  void dispose() => _onDispose();
}
