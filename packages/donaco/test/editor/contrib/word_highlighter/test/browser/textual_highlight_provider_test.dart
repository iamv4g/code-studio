// Upstream's tests of it are with those of the other providers, in word_highlighter_test.
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/contrib/word_highlighter/browser/textual_highlight_provider.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/common/test_text_model.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  const provider = TextualHighlightProvider();

  TextModel create(String text) {
    final model = createTextModel(text);
    addTearDown(model.dispose);
    return model;
  }

  List<Range>? find(ITextModel model, Position position) => provider
      .provideDocumentHighlights(model, position, .none)
      ?.map((it) => it.range)
      .toList();

  test('finds whole words with the same case', () {
    final model = create('foo.foo Foo foob\n_foo foo-foo');
    expect(find(model, const Position(1, 4)), const [
      Range(1, 1, 1, 4),
      Range(1, 5, 1, 8),
      Range(2, 6, 2, 9),
      Range(2, 10, 2, 13),
    ]);
    final highlights = provider.provideDocumentHighlights(
      model,
      const Position(1, 1),
      .none,
    )!;
    expect(
      {for (final it in highlights) it.kind},
      {DocumentHighlightKind.text},
    );
  });

  test('takes no word for an expression', () {
    expect(find(create('1.5 1x5 1.5'), const Position(1, 1)), const [
      Range(1, 1, 1, 4),
      Range(1, 9, 1, 12),
    ]);
  });

  test('finds nothing where no word is, and in a text that is gone', () {
    final model = create('foo  foo');
    expect(find(model, const Position(1, 5)), isEmpty);
    expect(
      provider.provideMultiDocumentHighlights(
        model,
        const Position(1, 5),
        const [],
        .none,
      ),
      isEmpty,
    );
    final gone = createTextModel('foo')..dispose();
    expect(find(gone, const Position(1, 1)), isNull);
    expect(
      provider.provideMultiDocumentHighlights(gone, const Position(1, 1), [
        model,
      ], .none),
      isNull,
    );
  });

  test('finds the word in all texts', () {
    final model = create('foo bar');
    final other = create('bar foo foo');
    final without = create('bar');
    final gone = createTextModel('foo')..dispose();
    final found = provider.provideMultiDocumentHighlights(
      model,
      const Position(1, 2),
      [other, gone, without],
      .none,
    )!;
    expect(
      {for (final it in found.entries) it.key: it.value.length},
      {model.uri: 1, other.uri: 2, without.uri: 0},
    );
    expect(provider.selector.languageIds, ['*']);
  });
}
