import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_item.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggestion_sorter.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import 'suggest_items.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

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

  group('a long list', () {
    /// How often it stops if each slice is over at once.
    int slices(List<SuggestItem> items) {
      final sorter = SuggestionSorter(items, .inline);
      var result = 0;
      while (!sorter.run(TimeSlices(length: .zero))) {
        result++;
      }
      expect(sorter.sorted.labels, [...items.labels]..sort());
      return result;
    }

    List<SuggestItem> shuffled(int count) => [
      for (var i = 0; i < count; i++)
        createSuggestItem('${10000 + i * 7919 % count}', 0),
    ];

    test('that is in order is only looked at', () {
      expect(
        slices([
          for (var i = 0; i < 6144; i++) createSuggestItem('${10000 + i}', 0),
        ]),
        3 + 3,
      );
    });

    test('stops after some thousand items, and a short one never', () {
      expect(slices(shuffled(100)), 0);
      expect(slices(shuffled(6144)), 45);
    });

    test('with many that are equal', () {
      final items = [
        for (var i = 0; i < 5000; i++) createSuggestItem('a${i % 3}', 0),
      ];
      final sorter = SuggestionSorter(items, .inline);
      while (!sorter.run(TimeSlices(length: .zero))) {}
      expect(sorter.sorted, [
        for (var rest = 0; rest < 3; rest++)
          for (var i = rest; i < 5000; i += 3) same(items[i]),
      ]);
    });
  });
}
