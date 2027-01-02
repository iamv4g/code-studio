import 'package:code_studio_parity/cursor_setup.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/completion_model.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_item.dart';

import 'measure.dart';

const _parts = [
  'get',
  'set',
  'model',
  'editor',
  'line',
  'on',
  'did',
  'change',
  'text',
  'view', //
  'cursor',
  'state',
  'is',
  'to',
  'string',
  'create',
  'number',
  'x',
  'range',
  'id',
];

/// 100 different words of 2 to 5 parts for each number, such as `getModelLine`.
String _word(int i) {
  final result = StringBuffer();
  var rest = (i * 7919 + 13) % 1000003;
  for (var n = 0; n < 2 + i % 4; n++) {
    final part = _parts[rest % 20];
    result.write(n == 0 ? part : part[0].toUpperCase() + part.substring(1));
    rest = rest ~/ 20 + i % 17;
  }
  return '$result${i % 100}';
}

class _Provider([final CompletionList? _list])
    with CompletionItemProviderDefaults {
  @override
  String get debugDisplayName => 'test';
  @override
  CompletionList? provideCompletionItems(
    ITextModel model,
    Position position,
    CompletionContext context,
    CancellationToken token,
  ) => _list;
}

/// The same work as in `suggest.ts`: the list of suggestions, without the drawing of it.
Future<void> main() async {
  for (final count in [1000, 10000, 100000]) {
    final completions = [
      for (var i = 0; i < count; i++)
        switch (_word(i)) {
          final word => CompletionItem(
            label: word,
            kind: i % 9 == 0 ? .snippet : .method,
            insertText: word,
          ),
        },
    ];
    const range = Range(1, 1, 1, 1);
    List<SuggestItem> newItems() {
      final answer = SuggestAnswer(
        _Provider(),
        CompletionList(completions),
        const Position(1, 1),
      );
      return [
        for (final item in completions)
          SuggestItem(
            item,
            answer,
            defaultRange: range,
            defaultInsertRange: range,
          ),
      ];
    }

    final text = createModel(
      'word',
      Configurations(const LanguageConfiguration()),
    );
    final features = LanguageFeatures()
      ..completion.register(
        const LanguageFilter(language: '*'),
        _Provider(CompletionList(completions)),
      );
    if (isWanted('$count items: ask a provider and sort')) {
      final times = <int>[];
      for (var i = 0; i < 7; i++) {
        final clock = Stopwatch()..start();
        final suggestions = await provideSuggestions(
          features,
          text,
          const Position(1, 1),
          snippets: .inline,
        );
        times.add(clock.elapsedMicroseconds);
        keep(suggestions!.items.length);
      }
      times.sort();
      print('$count items: ask a provider and sort, ns\t${times[3] * 1000}');
    }

    final items = newItems();
    CompletionModel newModel() => CompletionModel(
      items,
      column: 1,
      line: (leadingContent: '', characterCountDelta: 0),
      filterGraceful: true,
      matchOnWordStartOnly: true,
      snippetSuggestions: .inline,
    );
    void row(String name, int operations, int Function() run) {
      measure('$count items: $name', operations, (_) => keep(run()));
      check('$count items: $name', run());
    }

    row('make them', 1, () => newItems().length);
    row('show all', 1, () => newModel().items.length);
    final model = newModel();
    int type(String word) {
      var result = 0;
      for (var i = 0; i <= word.length; i++) {
        model.line = (
          leadingContent: word.substring(0, i),
          characterCountDelta: i,
        );
        result += model.items.length + (model.items.firstOrNull?.score ?? 0);
      }
      return result;
    }

    for (final word in ['s', 'set', 'getmodel', 'onDidChange', 'zzz']) {
      row('type $word, each letter', word.length + 1, () => type(word));
    }
    row('the letters set at once', 1, () {
      final other = newModel()
        ..line = (leadingContent: 'set', characterCountDelta: 3);
      return other.items.length + other.items.first.score;
    });
  }
}
