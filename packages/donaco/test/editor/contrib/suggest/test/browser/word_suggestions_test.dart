import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/word_suggestions.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';
import '../../../../test/common/test_tokenization_support.dart';

class _Provider(final List<String> _labels)
    with CompletionItemProviderDefaults {
  int asked = 0;

  @override
  String get debugDisplayName => 'test';

  @override
  CompletionList provideCompletionItems(
    ITextModel model,
    Position position,
    CompletionContext context,
    CancellationToken token,
  ) {
    asked++;
    return CompletionList([
      for (final label in _labels)
        CompletionItem(label: label, kind: .method, insertText: label),
    ]);
  }
}

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  const contributions = [
    ...EditorServices.defaultContributions,
    SuggestController.contribution,
  ];

  EditorServices servicesWith([Map<String, Object?> settings = const {}]) {
    final services = createTestServices(
      settings: settings,
      contributions: contributions,
    );
    for (final id in ['a', 'b']) {
      services.languages.registerLanguage(LanguageExtensionPoint(id: id));
    }
    return services;
  }

  ITextModel create(
    EditorServices services,
    String value, {
    String language = 'a',
  }) {
    final text = services.createText(value, language: language);
    addTearDown(() {
      if (!text.isDisposed) text.dispose();
    });
    return text;
  }

  Future<List<String>?> ask(
    WordSuggestions provider,
    ITextModel text, [
    Position position = const Position(1, 1),
    CancellationToken token = .none,
  ]) async {
    final list = await provider.provideCompletionItems(
      text,
      position,
      const CompletionContext(triggerKind: .invoke),
      token,
    );
    return list == null
        ? null
        : [for (final item in list.suggestions) item.label];
  }

  WordSuggestions providerOf(EditorServices services) {
    final provider = WordSuggestions(services);
    addTearDown(provider.dispose);
    return provider;
  }

  test('textualSuggest, issue #17785', () async {
    final services = servicesWith();
    final text = create(services, 'foobar\nf f');
    expect(await ask(providerOf(services), text, const Position(2, 2)), [
      'foobar',
    ]);
  });

  test('an item is a text', () async {
    final services = servicesWith();
    final list = await providerOf(services).provideCompletionItems(
      create(services, 'foo'),
      const Position(1, 4),
      const CompletionContext(triggerKind: .invoke),
      .none,
    );
    expect(list!.suggestions, isEmpty);
    final other = await providerOf(services).provideCompletionItems(
      create(services, 'foo '),
      const Position(1, 5),
      const CompletionContext(triggerKind: .invoke),
      .none,
    );
    final item = other!.suggestions.single;
    expect(
      (item.label, item.insertText, item.kind, item.range),
      ('foo', 'foo', CompletionItemKind.text, null),
    );
  });

  test('the setting says which texts', () async {
    const own = ['own'];
    const same = ['own', 'same'];
    for (final (setting, words) in [
      (null, same),
      ('matchingDocuments', same),
      // Nothing suggests behind the cursor.
      ('offWithInlineSuggestions', same),
      ('what nobody knows', same),
      ('currentDocument', own),
      ('allDocuments', ['own', 'other', 'same']),
      ('off', null),
    ]) {
      final services = servicesWith({'editor.wordBasedSuggestions': setting});
      create(services, 'other', language: 'b');
      create(services, 'same');
      final text = create(services, 'own ');
      expect(
        await ask(providerOf(services), text, const Position(1, 5)),
        words,
        reason: '$setting',
      );
    }
  });

  test('a language can have a setting of its own', () async {
    final services = servicesWith({
      'editor.wordBasedSuggestions': 'allDocuments',
      'editor.wordBasedSuggestions b': 'off',
    });
    final provider = providerOf(services);
    final a = create(services, 'foo ');
    final b = create(services, 'bar ', language: 'b');
    expect(await ask(provider, a, const Position(1, 5)), ['foo', 'bar']);
    expect(await ask(provider, b), isNull);
    expect(await ask(provider, a, const Position(1, 5)), ['foo', 'bar']);
  });

  test('the part of a text at the position can have another setting', () async {
    final services = servicesWith({'editor.wordBasedSuggestions b': 'off'});
    final inner = services.languages.languageIdCodec
        .encodeLanguageId('b')
        .value;
    final registration = tokenizationRegistry.register(
      'a',
      TestTokenizationSupport(
        (_, state) => (tokens: [0, 0, 4, inner], endState: state),
      ),
    );
    addTearDown(registration.dispose);
    final provider = providerOf(services);
    final text = create(services, 'foo bar');
    text.tokenization.forceTokenization(1);
    expect(text.getLanguageIdAtPosition(1, 6), 'b');
    expect(await ask(provider, text, const Position(1, 6)), isNull);
    expect(await ask(provider, text, const Position(1, 2)), ['bar']);
  });

  test(
    'a text that an editor shows counts, and one that is closed not',
    () async {
      final services = servicesWith();
      final provider = providerOf(services);
      final text = create(services, 'foo ');
      final other = create(services, 'bar');
      final foreign = createWholeEditor('baz', services: services).text;
      expect(services.texts, [text, other, foreign]);
      expect(await ask(provider, text, const Position(1, 5)), ['foo', 'bar']);
      other.dispose();
      expect(services.texts, [text, foreign]);
      expect(await ask(provider, text, const Position(1, 5)), ['foo']);
    },
  );

  test('the words are those of the language that asks', () async {
    final services = servicesWith({
      'editor.wordBasedSuggestions': 'allDocuments',
    });
    services.languageConfigurations.register(
      'b',
      LanguageConfiguration(wordPattern: RegExp(r'[a-z-]+')),
    );
    final provider = providerOf(services);
    final a = create(services, 'foo-bar ');
    final b = create(services, 'x ', language: 'b');
    expect(await ask(provider, a, const Position(1, 9)), ['foo', 'bar', 'x']);
    expect(await ask(provider, b, const Position(1, 3)), ['x', 'foo-bar']);
    expect(await ask(provider, a, const Position(1, 9)), ['foo', 'bar', 'x']);
  });

  test('it ends after 10,000 words, with a part', () async {
    final services = servicesWith();
    final provider = providerOf(services);
    final text = create(
      services,
      [for (var i = 0; i < 12000; i++) 'w$i'].join('\n'),
    );
    create(services, 'other');
    expect(await ask(provider, text), hasLength(10240 - 1));
    for (final (count, goesOn) in [
      (9999, true),
      (10000, true),
      (10001, false),
    ]) {
      text.setValue([for (var i = 0; i < count; i++) 'w$i'].join('\n'));
      expect((await ask(provider, text))!.contains('other'), goesOn);
    }
  });

  test('it ends with the editors', () async {
    final services = servicesWith();
    final provider = WordSuggestions(services);
    final text = create(
      services,
      [for (var i = 0; i < 90000; i++) 'foo bar'].join('\n'),
    );
    create(services, 'other');
    final answer = ask(provider, text);
    provider.dispose();
    expect(await answer, isNull);
  });

  test('it ends when nobody waits any more', () async {
    final services = servicesWith();
    final provider = providerOf(services);
    final text = create(
      services,
      [for (var i = 0; i < 90000; i++) 'foo bar'].join('\n'),
    );
    final source = CancellationTokenSource();
    addTearDown(source.dispose);
    final answer = ask(provider, text, const Position(1, 1), source.token);
    source.cancel();
    expect(await answer, isNull);
  });

  test('a text that closes while it is read', () async {
    final services = servicesWith();
    final provider = providerOf(services);
    final text = create(services, 'own ');
    final other = create(
      services,
      [for (var i = 0; i < 90000; i++) 'foo bar'].join('\n'),
    );
    final answer = ask(provider, text, const Position(1, 5));
    other.dispose();
    expect(await answer, contains('own'));
    expect(await ask(provider, text, const Position(1, 5)), ['own']);
  });

  group('in an editor', () {
    Future<List<String>> suggest(
      EditorServices services,
      ITextModel text,
    ) async {
      final suggestions = await provideSuggestions(
        services.languageFeatures,
        text,
        Position(1, text.getLineMaxColumn(1)),
      );
      addTearDown(suggestions!.dispose);
      return [for (final item in suggestions.items) item.completion.label];
    }

    test('the words come only if nobody else has something', () async {
      final services = servicesWith();
      final text = create(services, 'foo bar ');
      expect(await suggest(services, text), ['bar', 'foo']);

      final provider = _Provider([]);
      void register(ICompletionItemProvider provider) => addTearDown(
        services.languageFeatures.completion
            .register(const LanguageFilter(language: 'a'), provider)
            .dispose,
      );
      register(provider);
      expect(await suggest(services, text), ['bar', 'foo']);
      expect(provider.asked, 1);
      register(_Provider(['known']));
      expect(await suggest(services, text), ['known']);
    });

    test('there are none without the suggestions', () {
      final services = createTestServices();
      final text = create(services, 'foo ', language: 'plaintext');
      expect(services.languageFeatures.completion.has(text), isFalse);
    });
  });
}
