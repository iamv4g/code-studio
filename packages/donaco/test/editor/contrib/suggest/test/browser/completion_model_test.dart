import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/completion_model.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggestion_sorter.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import 'suggest_items.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  late CompletionModel model;
  setUp(() {
    model = createCompletionModel([
      createSuggestItem('foo', 3),
      createSuggestItem('Foo', 3),
      createSuggestItem('foo', 2),
    ], 'foo');
  });

  void type(String leadingContent, int characterCountDelta) => model.line = (
    leadingContent: leadingContent,
    characterCountDelta: characterCountDelta,
  );

  test('filtering - cached', () {
    final before = model.items;
    expect(model.items, same(before));

    // still the same context
    type('foo', 0);
    expect(model.items, same(before));

    // different context, refilter
    type('foo1', 1);
    expect(model.items, isNot(same(before)));
  });

  test('complete/incomplete', () {
    expect(model.incompleteProviders, isEmpty);

    final incomplete = createCompletionModel([
      createSuggestItem('foo', 3, isIncomplete: true),
      createSuggestItem('foo', 2),
    ], 'foo');
    expect(incomplete.incompleteProviders, hasLength(1));
  });

  test('Fuzzy matching of snippets stopped working with inline snippet suggestions #49895', () {
    const position = Position(1, 2);
    final model = createCompletionModel(
      [
        for (final label in ['foobar1', 'foobar2', 'foobar3', 'foobar4'])
          createSuggestItem(label, 1, position: position),
        createSuggestItem('foobar5', 1, position: position),
        createSuggestItem('foofoo1', 1, isIncomplete: true, position: position),
      ],
      'f',
      column: 2,
    );
    expect(model.incompleteProviders, hasLength(1));
    expect(model.items, hasLength(6));
  });

  test('proper current word when length=0, #16380', () {
    model = createCompletionModel([
      createSuggestItem('    </div', 4),
      createSuggestItem('a', 0),
      createSuggestItem('p', 0),
      createSuggestItem('    </tag', 4),
      createSuggestItem('    XYZ', 4),
    ], '   <');
    expect(model.items.labels, ['    </div', '    </tag', 'a', 'p']);
  });

  test('keep snippet sorting with prefix: top, #25495', () {
    model = createCompletionModel(
      [
        createSuggestItem('Snippet1', 1, kind: .snippet),
        createSuggestItem('tnippet2', 1, kind: .snippet),
        createSuggestItem('semver', 1),
      ],
      's',
      snippets: .top,
    );
    expect(model.items.labels, ['Snippet1', 'semver']);
    // snippet really promoted
    expect(model.items[0].score, lessThan(model.items[1].score));
  });

  test('keep snippet sorting with prefix: bottom, #25495', () {
    model = createCompletionModel(
      [
        createSuggestItem('snippet1', 1, kind: .snippet),
        createSuggestItem('tnippet2', 1, kind: .snippet),
        createSuggestItem('Semver', 1),
      ],
      's',
      snippets: .bottom,
    );
    expect(model.items.labels, ['Semver', 'snippet1']);
    // snippet really demoted
    expect(model.items[0].score, lessThan(model.items[1].score));
  });

  test('keep snippet sorting with prefix: inline, #25495', () {
    model = createCompletionModel([
      createSuggestItem('snippet1', 1, kind: .snippet),
      createSuggestItem('tnippet2', 1, kind: .snippet),
      createSuggestItem('Semver', 1),
    ], 's');
    expect(model.items.labels, ['snippet1', 'Semver']);
    expect(model.items[0].score, greaterThan(model.items[1].score));
  });

  test('filterText seems ignored in autocompletion, #26874', () {
    model = createCompletionModel([
      createSuggestItem('Map - java.util', 1, filterText: 'Map'),
      createSuggestItem('Map - java.util', 1),
    ], 'M');
    expect(model.items, hasLength(2));

    type('Map ', 3);
    expect(model.items, hasLength(1));
  });

  test("Vscode 1.12 no longer obeys 'sortText' in completion items (from language server), #26096", () {
    const position = Position(1, 3);
    final items = [
      createSuggestItem(
        '<- groups',
        2,
        position: position,
        sortText: '00002',
        filterText: '  groups',
      ),
      createSuggestItem(
        'source',
        0,
        position: position,
        sortText: '00001',
        filterText: 'source',
      ),
    ]..sort(compareSuggestions);
    model = createCompletionModel(items, '  ', column: 3);
    expect(model.items.labels, ['source', '<- groups']);
  });

  test('Completion item sorting broken when using label details #153026', () {
    final items = [
      for (final label in ['ZZZ', 'AAA', 'III'])
        createSuggestItem(label, 0, kind: .operator),
    ]..sort(compareSuggestions);
    expect(items.labels, ['AAA', 'III', 'ZZZ']);
  });

  test(
    'Score only filtered items when typing more, score all when typing less',
    () {
      model = createCompletionModel([
        for (final label in ['console', 'co_new', 'bar', 'car', 'foo'])
          createSuggestItem(label, 0),
      ], '');
      expect(model.items, hasLength(5));

      // narrow down once
      type('c', 1);
      expect(model.items, hasLength(3));

      // query gets longer, narrow down the narrow-down'ed-set from before
      type('cn', 2);
      expect(model.items, hasLength(2));

      // query gets shorter, refilter everything
      type('', 0);
      expect(model.items, hasLength(5));
    },
  );

  test('Have more relaxed suggest matching algorithm #15419', () {
    model = createCompletionModel([
      for (final label in [
        'result',
        'replyToUser',
        'randomLolut',
        'car',
        'foo',
      ])
        createSuggestItem(label, 0),
    ], '');

    // query gets longer, narrow down the narrow-down'ed-set from before
    type('rlut', 4);
    expect(model.items.labels, [
      'result', // best with `rult`
      'replyToUser', // best with `rltu`
      'randomLolut', // best with `rlut`
    ]);
  });

  test('Emmet suggestion not appearing at the top of the list in jsx files, #39518', () {
    model = createCompletionModel([
      for (final label in [
        'from', 'form', 'form:get', 'testForeignMeasure', 'fooRoom', //
      ])
        createSuggestItem(label, 0),
    ], '');

    type('form', 4);
    expect(model.items, hasLength(5));
    expect(model.items.take(3).labels, ['form', 'form:get', 'from']);
  });
}
