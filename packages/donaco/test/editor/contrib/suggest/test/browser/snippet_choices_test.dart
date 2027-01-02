import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';
import 'suggest_items.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  late LanguageFeatures features;
  late CodeEditor editor;
  late SnippetController snippets;
  late SuggestController controller;

  setUp(() {
    features = LanguageFeatures();
    features.completion.register(
      const LanguageFilter(language: '*'),
      TestProvider.of([
        const CompletionItem(label: 'ending', kind: .value, insertText: 'end'),
      ]),
    );
    editor = createWholeEditor(
      '',
      // The user has asked for the choice, and not for values of a language.
      options: EditorOptions(
        suggest: const EditorSuggestOptions(hiddenKinds: {.value}),
      ),
      services: createTestServices(
        languageFeatures: features,
        contributions: const [
          SnippetController.contribution,
          SuggestController.contribution,
        ],
      ),
    );
    editor.viewModel.hasWidgetFocus = true;
    snippets = editor.getContribution(SnippetController.contribution)!;
    controller = SuggestController.of(editor)!;
  });

  String value() => editor.text.getValue();
  List<String> labels() => [
    for (final item in controller.list.items) item.completion.label,
  ];
  String? focused() => controller.list.focused?.item.completion.label;
  void run(String id) => editor.runCommand(id, source: 'keyboard');

  Future<void> insert(String snippet) async {
    snippets.insert(snippet);
    await pumpEventQueue();
  }

  test('shows its options, and nobody else is asked', () async {
    await insert(r'${1|one,two,three|}-${2:end}$0');
    expect(value(), 'one-end');
    expect(labels(), ['one', 'two', 'three']);
    expect(focused(), 'one');
    run('selectNextSuggestion');
    run('acceptSelectedSuggestion');
    expect(value(), 'two-end');
    expect(editor.selection, const Selection(1, 5, 1, 8));
    expect(controller.isVisible, isFalse);
    controller.trigger(showsAllKinds: true);
    await pumpEventQueue();
    expect(labels(), ['ending']);
  });

  test('shows them again, also after something else was typed', () async {
    await insert(r'${1|one,two,tree|}$0');
    controller
      ..cancel()
      ..trigger(showsAllKinds: true);
    await pumpEventQueue();
    expect(labels(), ['one', 'two', 'tree']);
    controller.cancel();
    editor.type('t');
    controller.trigger(showsAllKinds: true);
    await pumpEventQueue();
    expect(labels(), ['two', 'tree']);
  });

  test('a choice after another one shows its own', () async {
    await insert(r'${1|one,two|} ${2|three,four|}$0');
    run('acceptSelectedSuggestion');
    await pumpEventQueue();
    expect(labels(), ['three', 'four']);
  });

  test('goes when the user has left the snippet', () async {
    List<String> asked() => [
      for (final provider in features.completion.ordered(editor.text))
        provider.debugDisplayName,
    ];
    snippets.insert(r'${1|one,two|}');
    expect(asked().first, 'snippetChoiceCompletions');
    snippets.cancel();
    await pumpEventQueue();
    expect(controller.isVisible, isFalse);
    expect(asked(), ['wordbasedCompletions', 'test']);
  });

  test('goes with the text', () async {
    snippets.insert(r'${1|one,two|}');
    editor.setText(null);
    await pumpEventQueue();
    expect(controller.isVisible, isFalse);
  });

  test('is only for the one who is in the snippet', () async {
    await insert(r'${1|one,two|}$0');
    final provider = features.completion.ordered(editor.text).first;
    expect(provider.debugDisplayName, 'snippetChoiceCompletions');
    final other = editor.services.createText('one');
    addTearDown(other.dispose);
    CompletionList? ask(ITextModel text, int column) =>
        provider.provideCompletionItems(
          text,
          Position(1, column),
          const CompletionContext(triggerKind: .invoke),
          CancellationToken.none,
        ) as CompletionList?;
    final column = editor.position.column;
    expect(ask(editor.text, column)?.suggestions, hasLength(2));
    expect(ask(other, column), isNull);
    expect(ask(editor.text, column == 1 ? 2 : 1), isNull);
    snippets.cancel();
    expect(ask(editor.text, column), isNull);
  });
}
