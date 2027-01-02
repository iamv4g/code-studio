import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_item.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_memory.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/word_distance.dart';
import 'package:fake_async/fake_async.dart';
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

    test('without snippets their provider is not even asked', () async {
      var calls = 0;
      features.snippetCompletion = TestProvider((_, _, _, _) {
        calls++;
        return null;
      });
      await ask(snippets: .none);
      await ask(hiddenKinds: {CompletionItemKind.snippet});
      expect(calls, 0);
      await ask();
      expect(calls, 1);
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
      final all = await provideSuggestions(features, text, position);
      expect(all!.items, hasLength(3));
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

      // Three full parts to read, three to look at, and three to put in order.
      expect(slices(), 10);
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

  test('two letters in the wrong order, in a list that is not long', () {
    for (final (count, found, isGraceful) in [
      (2000, 2000, true),
      (2001, 0, true),
      (1, 0, false),
    ]) {
      final model = createCompletionModel(
        [for (var i = 0; i < count; i++) createSuggestItem('fob', 0)],
        'fbo',
        characterCountDelta: 3,
        filterGraceful: isGraceful,
      );
      expect(model.items, hasLength(found));
    }
  });

  test('the white space that an item replaces is not typed for it', () {
    List<String> found(String line, int delta) => createCompletionModel(
      [createSuggestItem('foo', 4, position: const Position(1, 5))],
      line,
      column: 5,
      characterCountDelta: delta,
    ).items.labels;
    expect(found('  \t f', 1), ['foo']);
    expect(found('  \t x', 1), isEmpty);
    // Some of it was deleted, or all.
    expect(found('   ', -1), ['foo']);
    expect(found('', -4), ['foo']);
    expect(found('', -6), ['foo']);
  });

  test('another letter in the same place looks at all of them again', () {
    final model = createCompletionModel([
      for (final label in ['ab', 'ax']) createSuggestItem(label, 0),
    ], '');
    for (final (typed, expected) in [
      ('a', ['ab', 'ax']),
      ('ab', ['ab']),
      ('ax', ['ax']),
    ]) {
      model.line = (leadingContent: typed, characterCountDelta: typed.length);
      expect(model.items.labels, expected);
    }
  });

  test('what fits is a list that nobody changes', () {
    final items = createCompletionModel([createSuggestItem('a', 0)], '').items;
    expect(() => items[0] = items[0], throwsUnsupportedError);
    expect(() => items.length = 0, throwsUnsupportedError);
  });

  test('the item that a provider asks for counts among the best ones', () {
    final memory = SuggestSelectionMemory(.first);
    int select(List<SuggestItem> items, String typed) => memory.select(
      text,
      position,
      createCompletionModel(
        items,
        typed,
        characterCountDelta: typed.length,
      ).items,
    );
    final items = [
      createSuggestItem('fob', 0),
      createSuggestItem('foo', 0),
      createSuggestItem('x_foo', 0, preselect: true),
    ];
    expect(select(items, ''), 2);
    expect(select(items, 'f'), 0);
    expect(select([items.first, items.last], 'fo'), 0);
  });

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

  group('the memory', () {
    final items = [
      for (final label in ['foo', 'bar', 'baz']) createSuggestItem(label, 0),
    ];
    const end = Position(1, 10);

    test('whether the details are open is kept for the next start', () {
      final storage = _Storage();
      final memory = SuggestMemory(storage);
      addTearDown(memory.dispose);
      expect(memory.areDetailsVisible, isFalse);
      memory.areDetailsVisible = false;
      expect(storage.writes, isEmpty);
      memory.areDetailsVisible = true;
      expect(memory.areDetailsVisible, isTrue);
      expect(storage.writes, ['suggest/details']);
      for (final isShared in [true, false]) {
        expect(
          storage.read('suggest/details', isShared: isShared),
          isShared ? 'true' : null,
        );
      }
      final after = SuggestMemory(storage);
      addTearDown(after.dispose);
      expect(after.areDetailsVisible, isTrue);
    });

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

    test('looks at the kind and the text, among the best ones only', () {
      final foo = createSuggestItem('foo', 0);
      for (final other in [
        createSuggestItem('foo', 0, kind: .method),
        createSuggestItem('fooo', 0),
        // As many characters as far as 32 are concerned.
        createSuggestItem('f' * 35, 0),
      ]) {
        final memory = SuggestSelectionMemory(.recentlyUsed)
          ..memorize(text, end, other);
        expect(memory.select(text, end, [items[1], foo]), 0);
        expect(memory.select(text, end, [items[1], other]), 1);
        expect(
          memory.select(text, end, [items[1], other..score = 1]),
          0,
          reason: 'it fits less well',
        );
        other.score = kNothingTyped;
      }
      final memory = SuggestSelectionMemory(.recentlyUsed)
        ..memorize(text, end, foo);
      final elsewhere = createTextModel('word word', languageId: 'other');
      addTearDown(elsewhere.dispose);
      expect(memory.select(elsewhere, end, [items[1], foo]), 0);
      // The first one of several that are the same.
      expect(memory.select(text, end, [items[1], foo, foo]), 1);
    });

    test('finds a label of any length, and not another text for it', () {
      for (final length in [31, 32, 33]) {
        final item = createSuggestItem('f' * length, 0);
        final memory = SuggestSelectionMemory(.recentlyUsed)
          ..memorize(text, end, item);
        expect(memory.select(text, end, [items[1], item]), 1);
      }
      final memory = SuggestSelectionMemory(.recentlyUsed);
      for (final (insertText, place) in [('foo()', 0), ('foo', 1)]) {
        memory.restore('[["plaintext", "foo", "property", "$insertText"]]');
        expect(memory.select(text, end, [items[1], items[0]]), place);
      }
    });

    test('of the last item is not for the one after white space', () {
      // As `line.substr(column - 10, column - 1)` of upstream, which a minus counts from
      // the end.
      for (final (line, column, isAfterSpace) in [
        ('abcdefgh ', 10, true),
        ('abcdefgh ij', 10, true),
        ('abcdefghij k', 11, true),
        ('abcdefghij k', 12, false),
        (' bc', 2, true),
        ('a c', 2, false),
        ('abcdefghijklmn ', 9, true),
        ('abcdefghij klmnopqrs', 1, false),
        ('', 1, false),
      ]) {
        final model = createTextModel(line);
        addTearDown(model.dispose);
        final memory = SuggestSelectionMemory(.recentlyUsed)
          ..memorize(model, end, items[2]);
        expect(
          memory.select(model, Position(1, column), items),
          isAfterSpace ? 0 : 2,
          reason: '"$line", $column',
        );
      }
    });

    test('after a word is for words', () {
      final line = createTextModel('a ');
      addTearDown(line.dispose);
      const afterSpace = Position(1, 3);
      final memory = SuggestSelectionMemory(.recentlyUsedByPrefix)
        ..memorize(line, afterSpace, items[2]);
      expect(memory.select(line, afterSpace, items), 0);
    });

    test('after an empty word counts for every word', () {
      final line = createTextModel('a ');
      addTearDown(line.dispose);
      final memory = SuggestSelectionMemory(.recentlyUsedByPrefix)
        ..memorize(line, const Position(1, 3), items[2]);
      expect(memory.select(text, end, items), 2);
    });

    test('is written half a second later', () {
      fakeAsync((time) {
        final storage = _Storage();
        final memory = SuggestMemory(storage)
          ..memorize(text, end, items[1], mode: .recentlyUsed, isShared: true);
        time.elapse(const Duration(milliseconds: 499));
        expect(storage.writes, isEmpty);
        time.elapse(const Duration(milliseconds: 1));
        expect(storage.writes, ['suggest/memories/recentlyUsed']);
        memory.dispose();
        expect(storage.writes, hasLength(1));

        SuggestMemory()
          ..memorize(text, end, items[1], mode: .recentlyUsed, isShared: true)
          ..dispose();
        expect(time.pendingTimers, isEmpty);
      });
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
    test('none without the option, and without brackets', () async {
      final editor = createWholeEditor('(aa)');
      expect(await WordDistance.around(editor), same(WordDistance.none));
      editor.updateOptions(
        EditorOptions(suggest: const EditorSuggestOptions(localityBonus: true)),
      );
      expect(await WordDistance.around(editor), same(WordDistance.none));
    });

    /// An editor with brackets, and the option.
    CodeEditor create(String text) {
      final services = createTestServices();
      services.languageConfigurations.register(
        'plaintext',
        const LanguageConfiguration(brackets: [(open: '{', close: '}')]),
      );
      return createWholeEditor(
        text,
        services: services,
        options: EditorOptions(
          suggest: const EditorSuggestOptions(localityBonus: true),
        ),
      );
    }

    test('is that of the nearest place before the cursor', () async {
      final editor = create('{ far both { near { in both\n x both\n}\n}\n}')
        ..position = const Position(2, 3);
      final distance = await WordDistance.around(editor);
      int of(
        String label, {
        CompletionItemKind kind = .method,
        Position anchor = const Position(2, 2),
      }) => distance.of(
        anchor,
        createSuggestItem(label, 0, position: anchor, kind: kind).completion,
      );
      expect([of('in'), of('near'), of('far')], [0, 1, 1]);
      final missing = of('missing');
      expect(missing, 2);
      expect(of('in', kind: .keyword), missing);
      expect(of('x'), missing, reason: 'it is typed just now');
      expect(of('both'), 0, reason: 'the last one before the cursor');
      expect(of('both', anchor: const Position(1, 10)), 1);
      expect(of('both', anchor: const Position(1, 1)), 1);

      editor.position = const Position(1, 1);
      expect(of('in'), 0);
    });

    test('there is none without a text, and if nobody wants it', () async {
      final editor = create('{\nx\n}')..position = const Position(2, 1);
      expect(await WordDistance.around(editor), isNot(same(WordDistance.none)));
      editor.updateOptions(
        EditorOptions(
          suggest: const EditorSuggestOptions(localityBonus: false),
        ),
      );
      expect(await WordDistance.around(editor), same(WordDistance.none));
      editor
        ..updateOptions(
          EditorOptions(
            suggest: const EditorSuggestOptions(localityBonus: true),
          ),
        )
        ..setText(null);
      expect(await WordDistance.around(editor), same(WordDistance.none));
    });

    test('a word is before the cursor from its second letter on', () async {
      final editor = create('{ both {\n both\n}\n}')
        ..position = const Position(3, 1);
      final distance = await WordDistance.around(editor);
      int of(int column) {
        final anchor = Position(2, column);
        return distance.of(
          anchor,
          createSuggestItem('both', 0, position: anchor).completion,
        );
      }

      expect([of(2), of(3)], [1, 0]);
    });

    test('comes from the lines up to the last one', () async {
      final editor = create('{\n${'x\n' * 600}last\n}{ behind')
        ..position = const Position(2, 1);
      final distance = await WordDistance.around(editor);
      int of(String label) => distance.of(
        editor.position,
        createSuggestItem(label, 0, position: editor.position).completion,
      );
      expect([of('last'), of('behind')], [0, 2]);
    });

    test('is given up when nobody waits for it, or the text changes', () async {
      for (final act in <void Function(CodeEditor)>[
        (editor) => editor.type('x'),
        (_) => source.cancel(),
        (editor) => editor.text.dispose(),
      ]) {
        final editor = create('{\n${'some words in a line\n' * 100000}}')
          ..position = const Position(3, 1);
        final distance = WordDistance.around(editor, token: source.token);
        act(editor);
        expect(await distance, same(WordDistance.none));
      }
    });

    test('rests when a slice is over, and only then', () {
      for (final (length, rests) in [
        (const Duration(hours: 1), false),
        (Duration.zero, true),
      ]) {
        final editor = create('{\n${'some words in a line\n' * 2000}}')
          ..position = const Position(3, 1);
        fakeAsync((time) {
          WordDistance? distance;
          unawaited(
            WordDistance.around(
              editor,
              slices: TimeSlices(length: length),
            ).then((it) => distance = it),
          );
          time.flushMicrotasks();
          expect(distance == null, rests);
          time.elapse(const Duration(seconds: 1));
          expect(distance, isNotNull);
        });
      }
    });

    test('takes long, and holds nothing up', () async {
      final editor = create('{\n${'some words in a line\n' * 100000}}')
        ..position = const Position(3, 1);
      var turns = 0;
      final timer = Timer.periodic(Duration.zero, (_) => turns++);
      expect(await WordDistance.around(editor), isNot(same(WordDistance.none)));
      timer.cancel();
      expect(turns, greaterThan(1));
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
