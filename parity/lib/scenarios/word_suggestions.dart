import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/word_suggestions.dart';

import '../scenario.dart';
import 'code_editor.dart';
import 'find_model.dart';

/// Covers the words of the open texts of `editorWorkerService.ts` and `textualSuggest` of
/// `editorWebWorker.ts`: which words are suggested while texts change and close.
class WordSuggestionsScenario extends Scenario {
  const WordSuggestionsScenario();

  @override
  String get name => 'wordSuggestions';

  static T _oneOf<T>(Rng rng, List<T> values) =>
      values[rng.below(values.length)];

  static String _line(Rng rng, int copy) => [
    for (var i = rng.below(5); i > 0; i--)
      '${_oneOf(rng, const ['foo', 'bar', 'fooBar', 'x', 'é', '漢字', r'a$', 'a-b', '12', '0x1F', '1e3', '.5', '-7', '1a', '😀', '-.5x', '.', '\u3000', '\u2003a', '1.2.3', 'Infinity', '+1', '', '  '])}'
          '${rng.below(4) == 0 ? copy % 40 : ''}',
  ].join(_oneOf(rng, const [' ', '.', '-', ' ']));

  @override
  Object? generate(Rng rng) {
    final lengths = [
      for (var i = rng.below(3); i >= 0; i--)
        rng.below(25) == 0 ? 200 + rng.below(700) : 1 + rng.below(8),
    ];
    List<Object?> edit(int length) {
      // From the last line to the first, so that they do not touch.
      final edits = <List<Object?>>[];
      var end = length + 3;
      for (var i = rng.below(3); i >= 0 && end > 1; i--) {
        final last = 1 + rng.below(end - 1);
        final first = rng.below(3) > 0
            ? last
            : 1 + rng.below(last).clamp(0, last - 1);
        edits.add([
          first,
          1 + rng.below(6),
          last,
          6 + rng.below(8),
          rng.below(3) == 0
              ? [
                  for (
                    var n = rng.below(150) == 0 ? 600 : rng.below(5);
                    n >= 0;
                    n--
                  )
                    _line(rng, n),
                ].join('\n')
              : _line(rng, i),
        ]);
        end = first;
      }
      return edits;
    }

    return {
      'patterns': [
        for (var i = 0; i < 2; i++)
          _oneOf(rng, const [
            r'[a-zA-Z_]\w*',
            // That of a language without one, and that of TypeScript.
            r'''(-?\d*\.\d\w*)|([^\`\~\!\@\#\$\%\^\&\*\(\)\-\=\+\[\{\]\}\\\|\;\:\'\"\,\.\<\>\/\?\s]+)''',
            r'''(-?\d*\.\d\w*)|([^\`\~\!\@\%\^\&\*\(\)\-\=\+\[\{\]\}\\\|\;\:\'\"\,\.\<\>/\?\s]+)''',
            r'-?\d*\.\d\w*|[^\s\-.$]+',
            r'[a-z]+',
            r'\S+',
            r'[a-z0-9 ]+',
          ]),
      ],
      'setting': _oneOf(rng, const [
        null,
        'off',
        'currentDocument',
        'matchingDocuments',
        'allDocuments',
        'allDocuments',
        'offWithInlineSuggestions',
      ]),
      'texts': [
        for (final length in lengths)
          {
            'language': rng.below(2),
            'lines': [for (var i = 0; i < length; i++) _line(rng, i)],
          },
      ],
      'steps': [
        for (var i = 2 + rng.below(8); i > 0; i--)
          if (rng.below(lengths.length) case final text) ...[
            switch (rng.below(12)) {
              0 => ['set', text, _line(rng, i)],
              1 => ['undo', text],
              2 => ['redo', text],
              3 when rng.below(3) == 0 => ['close', text],
              _ => ['edit', text, edit(lengths[text])],
            },
            if (rng.below(3) > 0)
              [
                'ask',
                rng.below(lengths.length),
                1 + rng.below(lengths[text] + 2),
                1 + rng.below(12),
              ],
          ],
      ],
    };
  }

  @override
  Object? run(Object? input) => runWithTimers((work) {
    final values = input! as Map<String, Object?>;
    final patterns = values['patterns']! as List<Object?>;
    final texts = values['texts']! as List<Object?>;
    final steps = values['steps']! as List<Object?>;
    final store = DisposableStore();
    final services = store.add(
      createEditorServices(
        store,
        [],
        configuration: FixedConfiguration({
          'editor.wordBasedSuggestions': values['setting'],
        }),
      ),
    );
    for (final (i, pattern) in patterns.indexed) {
      services.languages.registerLanguage(LanguageExtensionPoint(id: 'l$i'));
      services.languageConfigurations.register(
        'l$i',
        LanguageConfiguration(wordPattern: RegExp(pattern! as String)),
      );
    }
    final models = [
      for (final text in texts)
        if (text case {
          'language': final int language,
          'lines': final List<Object?> lines,
        })
          services.createText(
            lines.join('\n'),
            language: 'l$language',
            defaultEol: .lf,
          ),
    ];
    final provider = store.add(WordSuggestions(services));
    final result = <Object?>[];
    for (final step in steps) {
      final [kind, index, ...rest] = step! as List<Object?>;
      final model = models[index! as int];
      if (model.isDisposed) continue;
      switch (kind) {
        case 'edit':
          model.pushEditOperations(const [], [
            for (final edit in rest.single! as List<Object?>)
              if (edit case [
                final int startLine,
                final int startColumn,
                final int endLine,
                final int endColumn,
                final String text,
              ])
                .replace(
                  model.validateRange(
                    Range(startLine, startColumn, endLine, endColumn),
                  ),
                  text,
                ),
          ], (_) => null);
        case 'set':
          model.setValue(rest.single! as String);
        case 'undo':
          model.undo();
        case 'redo':
          model.redo();
        case 'close':
          model.dispose();
        case 'ask':
          CompletionList? answer;
          var isAnswered = false;
          unawaited(
            provider
                .provideCompletionItems(
                  model,
                  model.validatePosition(
                    Position(rest[0]! as int, rest[1]! as int),
                  ),
                  const CompletionContext(triggerKind: .invoke),
                  .none,
                )
                .then((list) {
                  answer = list;
                  isAnswered = true;
                }),
          );
          work.runMicrotasks();
          while (!isAnswered) {
            work
              ..runAllTimers()
              ..runMicrotasks();
          }
          result.add(
            answer == null
                ? null
                : ([for (final item in answer!.suggestions) item.label]
                    ..sort()),
          );
      }
      work.runMicrotasks();
    }
    for (final model in models) {
      if (!model.isDisposed) model.dispose();
    }
    store.dispose();
    return result;
  });
}
