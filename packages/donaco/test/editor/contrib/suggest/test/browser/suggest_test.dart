import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/common/test_text_model.dart';
import 'suggest_items.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  final selector = LanguageFilter(
    pattern: GlobPattern('bar/path'),
    scheme: 'foo',
  );
  late ITextModel model;
  late LanguageFeatures features;

  setUp(() {
    features = LanguageFeatures();
    model = createTextModel(
      'FOO\nbar\\BAR\nfoo',
      uri: ResourceUri.parse('foo:bar/path'),
    );
    features.completion.register(
      selector,
      TestProvider((_, position, _, _) {
        final range = Range.fromPositions(position);
        return CompletionList([
          CompletionItem(
            label: 'aaa',
            kind: .snippet,
            insertText: 'aaa',
            range: range,
          ),
          CompletionItem(
            label: 'zzz',
            kind: .snippet,
            insertText: 'zzz',
            range: range,
          ),
          CompletionItem(
            label: 'fff',
            kind: .property,
            insertText: 'fff',
            range: range,
          ),
        ]);
      }),
    );
  });
  tearDown(() => model.dispose());

  Future<List<String>> labelsWith(SnippetSuggestions snippets) async {
    final suggestions = await provideSuggestions(
      features,
      model,
      const Position(1, 1),
      snippets: snippets,
    );
    addTearDown(suggestions!.dispose);
    return suggestions.items.labels;
  }

  test('sort - snippet inline', () async {
    expect(await labelsWith(.inline), ['aaa', 'fff', 'zzz']);
  });

  test('sort - snippet top', () async {
    expect(await labelsWith(.top), ['aaa', 'zzz', 'fff']);
  });

  test('sort - snippet bottom', () async {
    expect(await labelsWith(.bottom), ['fff', 'aaa', 'zzz']);
  });

  test('sort - snippet none', () async {
    expect(await labelsWith(.none), ['fff']);
  });

  test('only from', () async {
    final foo = TestProvider.of(const [
      CompletionItem(label: 'jjj', kind: .property, insertText: 'jjj'),
    ]);
    features.completion.register(selector, foo);
    final suggestions = await provideSuggestions(
      features,
      model,
      const Position(1, 1),
      only: {foo},
    );
    final [item] = suggestions!.items;
    expect(item.provider, same(foo));
    suggestions.dispose();
  });

  test(
    'Ctrl+space completions stopped working with the latest Insiders, #97650',
    () async {
      final foo = TestProvider.of(const [
        CompletionItem(
          label: 'one',
          kind: .classType,
          insertText: 'one',
          insertRange: Range(1, 1, 1, 1),
          range: Range(1, 1, 1, 10),
        ),
        CompletionItem(
          label: 'two',
          kind: .classType,
          insertText: 'two',
          insertRange: Range(1, 1, 1, 1),
          range: Range(1, 2, 1, 10),
        ),
      ]);
      features.completion.register(selector, foo);
      final suggestions = await provideSuggestions(
        features,
        model,
        const Position(1, 1),
        only: {foo},
      );
      final [a, b] = suggestions!.items;
      expect(a.completion.label, 'one');
      expect(a.isInvalid, isFalse);
      expect(b.completion.label, 'two');
      expect(b.isInvalid, isTrue);
      suggestions.dispose();
    },
  );
}
