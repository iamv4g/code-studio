import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/completion_model.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_item.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_memory.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggestion_sorter.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/word_distance.dart';

import '../cursor_setup.dart';
import '../scenario.dart';

/// Covers `completionModel.ts`, the order of `suggest.ts` and `suggestMemory.ts`: which
/// items fit while the user types and deletes, in which order, which of their characters
/// are marked, and which one is selected.
class CompletionModelScenario extends Scenario {
  const CompletionModelScenario();

  @override
  String get name => 'completionModel';

  static const _parts = [
    'get',
    'set',
    'Set',
    'model',
    'Model',
    'on',
    'On',
    'x',
    'X',
    'foo',
    'bar', //
    'ab',
    'aB',
    '_',
    '-',
    '.',
    ' ',
    r'$',
    '<',
    '1',
    'é',
    'İ',
    'Σ',
    'ς',
    '漢',
    '😀',
  ];
  static const _typed = [
    'g', 'e', 's', 'S', 'm', 'o', 'n', 'x', 'f', 'b', 'a', 't', 'get', 'set', //
    'mo', '_', '.', ' ', 'é', 'σ', '1', 'İ',
  ];
  static const _lines = [
    '',
    ' ',
    '  <',
    'foo',
    'foo.',
    'x = ',
    // The memory looks at the last ten characters.
    'var name =',
    'var names =',
    'const x = ',
    'return foo.',
    '\t',
    'get',
    'é',
  ];

  static T _oneOf<T>(Rng rng, List<T> values) =>
      values[rng.below(values.length)];

  static String _word(Rng rng) => [
    for (var i = rng.below(4); i >= 0; i--)
      _oneOf(rng, rng.below(3) == 0 ? _parts : _parts.sublist(0, 11)),
  ].join();

  @override
  Object? generate(Rng rng) {
    final line = _oneOf(rng, _lines);
    final column = line.length + 1;
    var typed = '';
    final labels = [for (var i = 1 + rng.below(6); i > 0; i--) _word(rng)];
    return {
      'line': line,
      'items': [
        for (var i = rng.below(12); i >= 0; i--)
          if ((_oneOf(rng, labels), rng.below(30) > 0) case (
            final label,
            final hasLabel,
          ))
            {
              'label': hasLabel ? label : '',
              'kind': rng.below(3) == 0 ? 28 : rng.below(4) * 9,
              'provider': rng.below(3),
              // One that is used again was asked for an earlier position.
              if (rng.below(4) == 0) 'askedAt': 1 + rng.below(column),
              'start': rng.below(3) == 0
                  ? 1 + rng.below(column)
                  : column - line.trimLeft().length,
              'replace': column + rng.below(3),
              'hasInsert': rng.below(4) == 0,
              'line': rng.below(30) == 0 ? 2 : 1,
              // With neither of them the order of upstream contradicts itself, and is that
              // of the algorithm.
              if (!hasLabel)
                'sortText': '1'
              else if (rng.below(4) == 0)
                'sortText': _oneOf(rng, ['', '1', '2', 'B', 'a', label]),
              if (rng.below(4) == 0)
                'filterText': rng.below(3) == 0
                    ? label.toUpperCase()
                    : _word(rng),
              if (rng.below(8) == 0) 'preselect': true,
              if (rng.below(6) == 0) 'insertText': 'x',
            },
      ],
      // More than 2000 are compared without the mistakes of somebody who types.
      'copies': rng.below(300) == 0 ? 2001 : 1,
      'incomplete': rng.below(4),
      'snippets': _oneOf(rng, ['top', 'bottom', 'inline', 'none']),
      'filterGraceful': rng.below(3) > 0,
      'matchOnWordStartOnly': rng.below(3) > 0,
      'hasDistance': rng.below(4) == 0,
      'mode': _oneOf(rng, ['first', 'recentlyUsed', 'recentlyUsedByPrefix']),
      'steps': [
        for (var i = rng.below(7); i >= 0; i--)
          if (rng.below(4) == 0 && typed.isNotEmpty)
            {'typed': typed = typed.substring(0, rng.below(typed.length))}
          else
            {
              'typed': typed += _oneOf(rng, _typed),
              // Sometimes the next letter is there before somebody asks.
              if (rng.below(5) == 0) 'isSkipped': true,
              if (rng.below(3) == 0) 'take': rng.below(12),
            },
      ],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final line = input['line']! as String;
    final position = Position(1, line.length + 1);
    final providers = [for (var i = 0; i < 3; i++) _Provider()];
    final answers = [
      for (final (i, provider) in providers.indexed)
        SuggestAnswer(
          provider,
          CompletionList(const [], isIncomplete: i == input['incomplete']),
          position,
        ),
    ];
    final snippets = SnippetSuggestions.values.byName(
      input['snippets']! as String,
    );
    final items = <SuggestItem>[];
    for (var copy = input['copies']! as int; copy > 0; copy--) {
      for (final item
          in (input['items']! as List<Object?>).cast<Map<String, Object?>>()) {
        final line = item['line']! as int;
        final start = item['start']! as int;
        final range = Range(line, start, line, item['replace']! as int);
        items.add(
          SuggestItem(
            CompletionItem(
              label: item['label']! as String,
              kind: CompletionItemKind.values[item['kind']! as int],
              insertText: (item['insertText'] ?? item['label'])! as String,
              sortText: item['sortText'] as String?,
              filterText: item['filterText'] as String?,
              preselect: item['preselect'] == true,
              range: range,
              insertRange: item['hasInsert'] == true
                  ? Range(line, start, line, position.column)
                  : null,
            ),
            item['askedAt'] is int
                ? SuggestAnswer(
                    providers[item['provider']! as int],
                    answers[item['provider']! as int].list,
                    Position(1, item['askedAt']! as int),
                  )
                : answers[item['provider']! as int],
            defaultRange: range,
            defaultInsertRange: range,
          ),
        );
      }
    }
    final indices = Map<SuggestItem, int>.identity()
      ..addAll({for (final (i, item) in items.indexed) item: i});
    items.sort((a, b) {
      final order = compareSuggestions(a, b, snippets);
      return order != 0 ? order : indices[a]! - indices[b]!;
    });
    final model = CompletionModel(
      items,
      column: position.column,
      line: (leadingContent: line, characterCountDelta: 0),
      wordDistance: input['hasDistance']! as bool ? const _Distance() : .none,
      filterGraceful: input['filterGraceful']! as bool,
      matchOnWordStartOnly: input['matchOnWordStartOnly']! as bool,
      snippetSuggestions: snippets,
    );
    final configurations = Configurations(const LanguageConfiguration());
    final memory = SuggestSelectionMemory(
      SuggestSelection.values.byName(input['mode']! as String),
    );

    Object? describe(String typed) {
      final shown = model.items;
      final text = createModel('$line$typed', configurations);
      final cursor = Position(1, line.length + typed.length + 1);
      final selected = memory.select(text, cursor, shown);
      text.dispose();
      return [
        selected,
        model.longestLabel,
        [
          for (final item in shown.take(40))
            [
              indices[item],
              item.score,
              [
                for (final (:start, :end) in item.matches) [start, end],
              ],
              item.insertEndColumn,
              item.replaceEndColumn,
            ],
        ],
        shown.length,
        [
          for (final (i, provider) in providers.indexed)
            if (model.incompleteProviders.contains(provider)) i,
        ],
        [
          for (final provider in providers)
            [
              for (final item
                  in (model.itemsByProvider[provider] ?? const []).take(40))
                indices[item],
            ],
        ],
      ];
    }

    return [
      describe(''),
      for (final step
          in (input['steps']! as List<Object?>).cast<Map<String, Object?>>())
        if (step['typed']! as String case final typed)
          () {
            model.line = (
              leadingContent: '$line$typed',
              characterCountDelta: typed.length,
            );
            if (step['isSkipped'] == true) return null;
            final result = describe(typed);
            if (step['take'] case final int take when model.items.isNotEmpty) {
              final text = createModel('$line$typed', configurations);
              memory.memorize(
                text,
                Position(1, line.length + typed.length + 1),
                model.items[take % model.items.length],
              );
              text.dispose();
            }
            return result;
          }(),
    ];
  }
}

class _Provider() with CompletionItemProviderDefaults {
  @override
  String get debugDisplayName => 'test';

  @override
  CompletionList? provideCompletionItems(
    ITextModel model,
    Position position,
    CompletionContext context,
    CancellationToken token,
  ) => null;
}

class const _Distance() extends WordDistance {
  @override
  int of(Position anchor, CompletionItem item) => item.label.length % 3;
}
