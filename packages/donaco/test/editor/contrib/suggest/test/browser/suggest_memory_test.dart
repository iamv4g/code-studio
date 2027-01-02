import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_item.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_memory.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/common/test_text_model.dart';
import 'suggest_items.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  late ITextModel text;
  late List<SuggestItem> items;
  const start = Position(1, 1);

  setUp(() {
    text = createTextModel('This is some text.\nthis.\nfoo: ,');
    items = [createSuggestItem('foo', 0), createSuggestItem('bar', 0)];
  });
  tearDown(() => text.dispose());

  List<SuggestItem> withPreselection() => [
    createSuggestItem('fazz', 0),
    createSuggestItem('bazz', 0, preselect: true),
    createSuggestItem('bazz', 0, preselect: true),
    createSuggestItem('bazz', 0),
  ];

  test('AbstractMemory, select', () {
    expect(_OnlyTheDefault().select(text, start, withPreselection()), 1);
  });

  test('[No|Prefix|LRU]Memory honor selection boost', () {
    final items = withPreselection();
    for (final mode in SuggestSelection.values) {
      expect(SuggestSelectionMemory(mode).select(text, start, items), 1);
    }
  });

  test('NoMemory', () {
    final memory = SuggestSelectionMemory(.first);
    expect(memory.select(text, start, items), 0);
    expect(memory.select(text, start, []), 0);
    memory.memorize(text, start, items[0]);
  });

  test('LRUMemory', () {
    const position = Position(2, 6);
    final memory = SuggestSelectionMemory(.recentlyUsed)
      ..memorize(text, position, items[1]);

    expect(memory.select(text, position, items), 1);
    expect(memory.select(text, const Position(1, 3), items), 0);

    memory.memorize(text, position, items[0]);
    expect(memory.select(text, position, items), 0);

    expect(
      memory.select(text, position, [
        createSuggestItem('new', 0),
        createSuggestItem('bar', 0),
      ]),
      1,
    );
    expect(
      memory.select(text, position, [
        createSuggestItem('new1', 0),
        createSuggestItem('new2', 0),
      ]),
      0,
    );
  });

  test('`"editor.suggestSelection": "recentlyUsed"` should be a little more sticky #78571', () {
    final item1 = createSuggestItem('gamma', 0);
    final item2 = createSuggestItem('game', 0);
    final items = [item1, item2];

    final memory = SuggestSelectionMemory(.recentlyUsed);
    text.setValue('    foo.');
    memory.memorize(text, start, item2);
    // leading whitespace -> ignore recent items
    expect(memory.select(text, const Position(1, 2), items), 0);

    memory.memorize(text, const Position(1, 9), item2);
    expect(memory.select(text, const Position(1, 9), items), 1); // foo.

    text.setValue('    foo.g');
    // foo.g, 'gamma' and 'game' have the same score
    expect(memory.select(text, const Position(1, 10), items), 1);

    item1.score = 10;
    // foo.g, 'gamma' has higher score
    expect(memory.select(text, const Position(1, 10), items), 0);
  });

  test('intellisense is not showing top options first #43429', () {
    // ensure we don't memorize for whitespace prefixes
    const position = Position(2, 6);
    final memory = SuggestSelectionMemory(.recentlyUsed)
      ..memorize(text, position, items[1]);
    expect(memory.select(text, position, items), 1);

    expect(memory.select(text, const Position(3, 5), items), 0); // foo: |,
    expect(memory.select(text, const Position(3, 6), items), 1); // foo: ,|
  });

  test('PrefixMemory', () {
    text.setValue('constructor');
    final items = [
      for (final label in ['console', 'const', 'constructor', 'constant'])
        createSuggestItem(label, 0),
    ];
    final memory = SuggestSelectionMemory(.recentlyUsedByPrefix)
      ..memorize(text, const Position(1, 2), items[1]) // c -> const
      ..memorize(text, const Position(1, 3), items[0]) // co -> console
      ..memorize(text, const Position(1, 4), items[2]); // con -> constructor

    int at(int column) => memory.select(text, Position(1, column), items);
    expect(at(1), 0);
    expect(at(2), 1);
    expect(at(3), 0);
    expect(at(4), 2);
    expect(at(7), 2); // find substr
  });
}

class _OnlyTheDefault() extends SuggestSelectionMemory {
  this : super.withoutMemory();

  @override
  void memorize(ITextModel model, Position position, SuggestItem item) =>
      throw UnimplementedError();

  @override
  void restore(String text) => throw UnimplementedError();

  @override
  String toText() => throw UnimplementedError();
}
