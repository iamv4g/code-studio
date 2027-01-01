import 'dart:async';
import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_item.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_memory.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggestion_sorter.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/word_distance.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/words_in_line.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';
import '../../../../test/common/test_text_model.dart';
import 'suggest_items.dart';

class _List(super.suggestions) extends CompletionList {
  int disposals = 0;

  @override
  void dispose() => disposals++;
}

CompletionItem _item(
  String label, {
  CompletionItemKind kind = .method,
  String? insertText,
  bool insertAsSnippet = false,
  bool isDeprecated = false,
}) => CompletionItem(
  label: label,
  kind: kind,
  insertText: insertText ?? label,
  insertAsSnippet: insertAsSnippet,
  isDeprecated: isDeprecated,
);

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  const any = LanguageFilter(language: '*');
  const plaintext = LanguageFilter(language: 'plaintext');
  const position = Position(1, 3);
  late LanguageFeatures features;
  late ITextModel text;
  late CancellationTokenSource source;

  setUp(() {
    features = LanguageFeatures();
    text = createTextModel('word word');
    source = CancellationTokenSource();
  });
  tearDown(() {
    text.dispose();
    source.dispose();
  });

  Future<Suggestions?> ask({
    Map<ICompletionItemProvider, List<SuggestItem>> reused = const {},
    Set<CompletionItemKind> hiddenKinds = const {},
    SnippetSuggestions snippets = .inline,
    bool showDeprecated = true,
  }) => provideSuggestions(
    features,
    text,
    position,
    token: source.token,
    reused: reused,
    hiddenKinds: hiddenKinds,
    snippets: snippets,
    showDeprecated: showDeprecated,
  );

  group('providers', () {
    test(
      'one that never answers does not hold up a cancelled request',
      () async {
        final late = Completer<CompletionList?>();
        final atOnce = _List([_item('a')]);
        features.completion
          ..register(any, TestProvider((_, _, _, _) => late.future))
          ..register(any, TestProvider((_, _, _, _) => atOnce));
        final answer = ask();
        await pumpEventQueue();
        source.cancel();
        expect(await answer, isNull);
        expect(atOnce.disposals, 1);

        // It answers after all, and nobody gets the list.
        final list = _List([_item('b')]);
        late.complete(list);
        await pumpEventQueue();
        expect(list.disposals, 1);
      },
    );

    test('nobody is asked with a token that is cancelled already', () async {
      var calls = 0;
      features.completion.register(
        any,
        TestProvider((_, _, _, _) {
          calls++;
          return null;
        }),
      );
      source.cancel();
      expect(await ask(), isNull);
      expect(calls, 0);
    });

    test('the lists are disposed of with the suggestions', () async {
      final list = _List([_item('a')]);
      features.completion.register(any, TestProvider((_, _, _, _) => list));
      final suggestions = await ask();
      expect(list.disposals, 0);
      suggestions!.dispose();
      expect(list.disposals, 1);
    });

    test(
      'the next group is asked only if the better one has nothing',
      () async {
        final calls = <String>[];
        var better = <CompletionItem>[];
        features.completion
          ..register(
            any,
            TestProvider((_, _, _, _) {
              calls.add('any');
              return CompletionList([_item('a')]);
            }),
          )
          ..register(
            plaintext,
            TestProvider((_, _, _, _) {
              calls.add('plaintext');
              return CompletionList(better);
            }),
          );
        expect((await ask())!.items.labels, ['a']);
        expect(calls, ['plaintext', 'any']);

        better = [_item('b')];
        calls.clear();
        expect((await ask())!.items.labels, ['b']);
        expect(calls, ['plaintext']);
      },
    );

    test('the snippets come beside them, and count as no answer', () async {
      features
        ..snippetCompletion = TestProvider.of([_item('s', kind: .snippet)])
        ..completion.register(any, TestProvider.of([_item('a')]))
        ..completion.register(plaintext, TestProvider.of(const []));
      expect((await ask())!.items.labels, ['a', 's']);
      expect((await ask(snippets: .none))!.items.labels, ['a']);
      expect(
        (await ask(hiddenKinds: {CompletionItemKind.snippet}))!.items.labels,
        ['a'],
      );
    });

    test('what one said before is used again', () async {
      var calls = 0;
      final provider = TestProvider((_, _, _, _) {
        calls++;
        return CompletionList([_item('a')]);
      });
      features.completion.register(any, provider);
      final first = (await ask())!.items;
      final second = (await ask(reused: {provider: first}))!.items;
      expect(second.single, same(first.single));
      expect(calls, 1);
    });

    test('kinds and outdated items are left out', () async {
      features.completion.register(
        any,
        TestProvider.of([
          _item('a', isDeprecated: true),
          _item('b', kind: .text),
          _item('c'),
        ]),
      );
      expect((await ask())!.items.labels, ['a', 'b', 'c']);
      expect(
        (await ask(
          showDeprecated: false,
          hiddenKinds: {CompletionItemKind.text},
        ))!.items.labels,
        ['c'],
      );
    });

    test('snippets that come between two slices do not count', () async {
      final snippets = Completer<CompletionList?>();
      features.completion
        ..register(any, TestProvider.of([_item('fallback')]))
        ..register(
          const LanguageFilter(language: 'plaintext'),
          TestProvider((_, _, _, _) {
            return CompletionList([
              for (var i = 0; i < 100000; i++) _item('old', isDeprecated: true),
            ]);
          }),
        );
      features.snippetCompletion = TestProvider(
        (_, _, _, _) => snippets.future,
      );
      addTearDown(() => features.snippetCompletion = null);
      Timer.run(() => snippets.complete(CompletionList([_item('snip')])));
      final answer = await ask(showDeprecated: false);
      expect(answer!.items.labels, unorderedEquals(['fallback', 'snip']));
    });

    test('says whether a snippet needs the clipboard', () async {
      var insertAsSnippet = false;
      features.completion.register(
        any,
        TestProvider(
          (_, _, _, _) => CompletionList([
            _item(
              'a',
              insertText: r'$CLIPBOARD',
              insertAsSnippet: insertAsSnippet,
            ),
          ]),
        ),
      );
      expect((await ask())!.needsClipboard, isFalse);
      insertAsSnippet = true;
      expect((await ask())!.needsClipboard, isTrue);
    });

    test('an item without a range is for the word', () async {
      features.completion.register(any, TestProvider.of([_item('a')]));
      final item = (await ask())!.items.single;
      expect(
        (item.startColumn, item.insertEndColumn, item.replaceEndColumn),
        (1, 3, 5),
      );
    });

    test('100,000 items are sorted while other things go on', () async {
      final items = [
        for (var i = 0; i < 100000; i++) _item('${(i * 7919) % 100000}'),
      ];
      features.completion.register(any, TestProvider.of(items));
      var turns = 0;
      final timer = Timer.periodic(Duration.zero, (_) => turns++);
      final labels = (await ask())!.items.labels;
      timer.cancel();
      expect(labels, [...labels]..sort());
      expect(labels, hasLength(100000));
      expect(turns, greaterThan(1));
    });
  });

  test('an error of a provider is reported, and the others count', () async {
    final errors = expectReportedErrors();
    features
      ..snippetCompletion = TestProvider((_, _, _, _) => throw 'snippets')
      ..completion.register(any, TestProvider((_, _, _, _) => throw 'now'))
      ..completion.register(
        any,
        TestProvider((_, _, _, _) async => throw 'later'),
      )
      ..completion.register(any, TestProvider.of([_item('a')]));
    expect((await ask())!.items.labels, ['a']);
    expect(errors, unorderedEquals(['snippets', 'now', 'later']));
  });

  test('the order is that of the comparison, and of their places', () {
    final random = Random(1);
    const parts = ['a', 'A', 'b', 'ab', '\u0000', '\uffff', 'é', 'abc', ''];
    String word() => [
      for (var i = random.nextInt(6); i >= 0; i--)
        parts[random.nextInt(parts.length)],
    ].join();
    for (var round = 0; round < 300; round++) {
      final words = [for (var i = random.nextInt(9); i >= 0; i--) word()];
      final items = [
        for (var i = random.nextInt(200); i > 0; i--)
          createSuggestItem(
            words[random.nextInt(words.length)],
            0,
            kind: const <CompletionItemKind>[
              .snippet, .method, .text, //
            ][random.nextInt(3)],
            sortText: random.nextBool()
                ? null
                : words[random.nextInt(words.length)],
          ),
      ];
      final places = Map<SuggestItem, int>.identity()
        ..addAll({for (final (i, item) in items.indexed) item: i});
      for (final snippets in SnippetSuggestions.values) {
        final sorter = SuggestionSorter(items, snippets);
        // A busy machine needs several slices.
        while (!sorter.run(TimeSlices())) {}
        int compare(SuggestItem a, SuggestItem b) {
          final order = compareSuggestions(a, b, snippets);
          return order != 0 ? order : places[a]! - places[b]!;
        }

        expect(
          [for (final item in sorter.sorted) places[item]],
          [
            for (final item in [...items]..sort(compare)) places[item],
          ],
        );
      }
    }
  });

  test(
    'the filter goes on where it stopped, and with the next letter anew',
    () {
      final items = [
        for (var i = 0; i < 2000; i++) createSuggestItem('${i}x${i % 7}', 0),
      ];
      final model = createCompletionModel(items, '');
      void type(String word) =>
          model.line = (leadingContent: word, characterCountDelta: word.length);
      int slices() {
        var result = 1;
        while (!model.prepare(Duration.zero)) {
          result++;
        }
        return result;
      }

      expect(slices(), 8);
      expect(model.items, hasLength(2000));
      expect(model.prepare(Duration.zero), isTrue);

      type('1');
      expect(model.prepare(Duration.zero), isFalse);
      type('12');
      expect(model.prepare(Duration.zero), isFalse);
      // Somebody does not want to wait.
      final labels = model.items.labels;
      expect(
        labels,
        (createCompletionModel(
          items,
          '',
        )..line = (leadingContent: '12', characterCountDelta: 2)).items.labels,
      );
      expect(model.prepare(Duration.zero), isTrue);
    },
  );

  test('what is typed depends on where an item was asked for', () {
    SuggestItem at(String label, int column) =>
        createSuggestItem(label, column - 1, position: Position(1, column));
    for (final items in [
      [at('xa', 1), at('xb', 3)],
      [at('xb', 3), at('xa', 1)],
    ]) {
      expect(createCompletionModel(items, ' x', column: 3).items.labels, [
        'xb',
      ]);
    }
  });

  test('a letter whose lower case is longer', () {
    List<String> found(String typed) => createCompletionModel(
      [
        for (final label in ['info', 'is', 'İs', 'x'])
          createSuggestItem(label, 0),
      ],
      typed,
      characterCountDelta: typed.length,
    ).items.labels;
    expect(found('İ'), ['İs', 'info', 'is']);
    expect(found('İn'), ['İs']);
  });

  group('resolving', () {
    test('another label does not change what was found', () async {
      final item = const CompletionItem(
        label: 'foo',
        kind: .method,
        insertText: 'foo',
      );
      final provider = TestProvider(
        (_, _, _, _) => null,
        resolve: (_, _) => const CompletionItem(
          label: 'foobar(x)',
          kind: .method,
          insertText: 'foo',
        ),
      );
      final it = SuggestItem(
        item,
        SuggestAnswer(provider, CompletionList([item]), const Position(1, 1)),
        defaultRange: const Range(1, 1, 1, 1),
        defaultInsertRange: const Range(1, 1, 1, 1),
      );
      await it.resolve(CancellationToken.none);
      expect(it.completion.label, 'foobar(x)');
      final model = createCompletionModel([it], 'f', characterCountDelta: 1);
      expect(model.items.single.matches, [(start: 0, end: 1)]);
      expect(it.label, 'foo');
    });

    SuggestItem itemOf(
      ProviderResult<CompletionItem> Function(
        CompletionItem,
        CancellationToken,
      )?
      resolve,
    ) {
      final completion = _item('a');
      return SuggestItem(
        completion,
        SuggestAnswer(
          TestProvider((_, _, _, _) => null, resolve: resolve),
          CompletionList([completion]),
          position,
        ),
        defaultRange: const Range(1, 1, 1, 3),
        defaultInsertRange: const Range(1, 1, 1, 3),
      );
    }

    test('there is nothing to ask for', () {
      expect(itemOf(null).isResolved, isTrue);
    });

    test('the provider is asked once, and its item counts', () async {
      var calls = 0;
      final item = itemOf((item, _) async {
        calls++;
        return item.copyWith(detail: 'more');
      });
      expect(item.isResolved, isFalse);
      await [item.resolve(source.token), item.resolve(.none)].wait;
      await item.resolve(.none);
      expect(item.isResolved, isTrue);
      expect(item.completion.detail, 'more');
      expect(calls, 1);
    });

    test('it goes on as long as somebody waits', () async {
      final answers = <Completer<CompletionItem?>>[];
      final tokens = <CancellationToken>[];
      final item = itemOf((_, token) {
        tokens.add(token);
        answers.add(Completer());
        return answers.last.future;
      });
      final other = CancellationTokenSource();
      unawaited(item.resolve(source.token));
      unawaited(item.resolve(other.token));
      source.cancel();
      expect(tokens.single.isCancellationRequested, isFalse);
      other.cancel();
      expect(tokens.single.isCancellationRequested, isTrue);

      // The next one asks again, and the old answer is late.
      final again = item.resolve(.none);
      answers.first.complete(_item('old'));
      answers.last.complete(_item('new'));
      await again;
      expect(item.completion.label, 'new');
      expect(answers, hasLength(2));
    });

    test('after an error the item stays as it is', () async {
      final errors = expectReportedErrors();
      final item = itemOf((_, _) => throw 'broken');
      await item.resolve(.none);
      expect(errors, ['broken']);
      expect(item.isResolved, isTrue);
      expect(item.completion.label, 'a');
    });
  });

  group('the memory', () {
    final items = [
      for (final label in ['foo', 'bar', 'baz']) createSuggestItem(label, 0),
    ];
    const end = Position(1, 10);

    test('is there again after a start, with the newest one first', () {
      for (final mode in [
        SuggestSelection.recentlyUsed,
        SuggestSelection.recentlyUsedByPrefix,
      ]) {
        final before = SuggestSelectionMemory(mode)
          ..memorize(text, end, items[2])
          ..memorize(text, end, items[1]);
        final after = SuggestSelectionMemory(mode)..restore(before.toText());
        expect(after.select(text, end, items), 1);
      }
    });

    test('forgets the oldest ones', () {
      final memory = SuggestSelectionMemory(.recentlyUsed)
        ..memorize(text, end, items[1]);
      for (var i = 0; i < 299; i++) {
        memory.memorize(text, end, createSuggestItem('$i', 0));
      }
      expect(memory.select(text, end, items), 1);
      memory.memorize(text, end, createSuggestItem('one more', 0));
      expect(memory.select(text, end, items), 0);
    });

    test('takes nothing from a text that is not its own', () {
      for (final kept in ['', '{', '{}', '[1, [2], ["a", "b", "no", "c"]]']) {
        final memory = SuggestSelectionMemory(.recentlyUsed)..restore(kept);
        expect(memory.select(text, end, items), 0);
        expect(memory.toText(), '[]');
      }
    });

    test('is written once for several items, and at the end', () async {
      final storage = _Storage();
      final memory = SuggestMemory(storage);
      void take(SuggestItem item, SuggestSelection mode) =>
          memory.memorize(text, end, item, mode: mode, isShared: false);
      take(items[1], .first);
      take(items[1], .recentlyUsed);
      take(items[2], .recentlyUsed);
      expect(storage.writes, isEmpty);
      memory.dispose();
      expect(storage.writes, ['suggest/memories/recentlyUsed']);

      final after = SuggestMemory(storage);
      addTearDown(after.dispose);
      int select({required bool isShared}) => after.select(
        text,
        end,
        items,
        mode: .recentlyUsed,
        isShared: isShared,
      );
      expect(select(isShared: false), 2);
      expect(select(isShared: true), 0);
    });
  });

  group('the distance', () {
    test('words', () {
      expect(
        wordsIn(
          'a 1 0x1F b1 1e3 -2.5 c',
          RegExp(r'[^\s]+'),
        ).map((it) => '${it.start}${it.word}'),
        ['0a', '9b1', '21c'],
      );
      // It would go on forever, or find nothing but empty words.
      expect(wordsIn('ab', RegExp('x*')), isEmpty);
    });

    test('none without the option, and without brackets', () async {
      final editor = createWholeEditor('(aa)');
      expect(await WordDistance.around(editor), same(WordDistance.none));
      editor.updateOptions(
        EditorOptions(suggest: const EditorSuggestOptions(localityBonus: true)),
      );
      expect(await WordDistance.around(editor), same(WordDistance.none));
    });

    test('a change of the text while it is read', () async {
      final services = createTestServices();
      services.languageConfigurations.register(
        'plaintext',
        const LanguageConfiguration(brackets: [(open: '{', close: '}')]),
      );
      final editor = createWholeEditor(
        '{\n${'some words in a line\n' * 100000}}',
        services: services,
        options: EditorOptions(
          suggest: const EditorSuggestOptions(localityBonus: true),
        ),
      )..position = const Position(3, 1);
      final distance = WordDistance.around(editor);
      editor.type('x');
      expect(await distance, same(WordDistance.none));
    });
  });
}

class _Storage() implements ISuggestMemoryStorage {
  final _values = <(String, bool), String>{};
  final writes = <String>[];

  @override
  String? read(String key, {required bool isShared}) =>
      _values[(key, isShared)];

  @override
  void write(String key, String value, {required bool isShared}) {
    writes.add(key);
    _values[(key, isShared)] = value;
  }
}
