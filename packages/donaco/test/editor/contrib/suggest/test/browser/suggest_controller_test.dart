import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/completion_model.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';
import 'suggest_items.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  late LanguageFeatures features;
  late CodeEditor editor;
  late SuggestController controller;
  setUp(() {
    features = LanguageFeatures();
    editor = createWholeEditor(
      '',
      services: createTestServices(
        languageFeatures: features,
        contributions: const [
          SnippetController.contribution,
          SuggestController.contribution,
        ],
      ),
    );
    editor.viewModel.hasWidgetFocus = true;
    controller = SuggestController.of(editor)!;
  });

  String value() => editor.text.getValue();

  void provide(
    List<CompletionItem> Function(ITextModel text, Position position) items, [
    ProviderResult<CompletionItem> Function(CompletionItem, CancellationToken)?
    resolve,
  ]) => features.completion.register(
    const LanguageFilter(language: '*'),
    TestProvider(
      (text, position, _, _) => CompletionList(items(text, position)),
      resolve: resolve,
    ),
  );

  CompletionItem item(
    String label, {
    String? insertText,
    Range? range,
    List<TextReplacement>? edits,
    bool isSnippet = false,
    CompletionItemKind kind = .snippet,
    String? sortText,
  }) => CompletionItem(
    label: label,
    kind: kind,
    insertText: insertText ?? label,
    insertAsSnippet: isSnippet,
    range: range,
    additionalTextEdits: edits,
    sortText: sortText,
  );

  CompletionItem withEdits(CompletionItem item, List<TextReplacement> edits) =>
      CompletionItem(
        label: item.label,
        kind: item.kind,
        insertText: item.insertText,
        range: item.range,
        additionalTextEdits: edits,
      );

  void setUpText(String text, Position position) {
    editor.text.setValue(text);
    editor.position = position;
  }

  Future<CompletionModel> trigger() {
    final result = Completer<CompletionModel>();
    late final IDisposable listener;
    listener = controller.model.onDidSuggest.listen((event) {
      listener.dispose();
      result.complete(event.list);
    });
    controller.trigger();
    return result.future.timeout(const Duration(seconds: 5));
  }

  void accept({bool keepsAlternatives = false}) {
    var wasCancelled = false;
    final listener = controller.model.onDidCancel.listen(
      (_) => wasCancelled = true,
    );
    controller.acceptSelected(keepsAlternatives: keepsAlternatives);
    listener.dispose();
    expect(wasCancelled, isTrue);
  }

  test('postfix completion reports incorrect position #86984', () async {
    provide(
      (_, _) => [
        item(
          'let',
          insertText: r'let ${1:name} = foo$0',
          isSnippet: true,
          range: const Range(1, 9, 1, 11),
          edits: const [TextReplacement(Range(1, 5, 1, 9), '')],
        ),
      ],
    );
    setUpText('    foo.le', const Position(1, 11));
    await trigger();
    accept();
    expect(value(), '    let name = foo');
  });

  test('use additionalTextEdits sync when possible', () async {
    provide(
      (_, position) => [
        item(
          'let',
          insertText: 'hello',
          range: .fromPositions(position),
          edits: const [TextReplacement(Range(1, 1, 1, 1), 'I came sync')],
        ),
      ],
      (item, _) async => item,
    );
    setUpText('hello\nhallo', const Position(2, 6));
    await trigger();
    accept();
    // insertText happens sync!
    expect(value(), 'I came synchello\nhallohello');
  });

  /// One item that gets its other edits when the returned function is called.
  (int Function() calls, void Function() answer) provideLate(
    TextReplacement edit,
  ) {
    var calls = 0;
    final answer = Completer<void>();
    provide(
      (_, position) => [
        item('let', insertText: 'hello', range: .fromPositions(position)),
      ],
      (item, _) async {
        calls++;
        await answer.future;
        return withEdits(item, [edit]);
      },
    );
    return (() => calls, answer.complete);
  }

  test('resolve additionalTextEdits async when needed', () async {
    final (calls, answer) = provideLate(
      const TextReplacement(Range(1, 1, 1, 1), 'I came late'),
    );
    setUpText('hello\nhallo', const Position(2, 6));
    await trigger();
    accept();
    // insertText happens sync!
    expect(value(), 'hello\nhallohello');
    expect(calls(), 1);

    // additional edits happened after a litte wait
    answer();
    await pumpEventQueue();
    expect(value(), 'I came latehello\nhallohello');

    // single undo stop
    editor.runCommand('undo');
    expect(value(), 'hello\nhallo');
  });

  test('resolve additionalTextEdits async when needed (typing)', () async {
    final (calls, answer) = provideLate(
      const TextReplacement(Range(1, 1, 1, 1), 'I came late'),
    );
    setUpText('hello\nhallo', const Position(2, 6));
    await trigger();
    accept();
    // insertText happens sync!
    expect(value(), 'hello\nhallohello');
    expect(calls(), 1);

    // additional edits happened after a litte wait
    expect(editor.selection, const Selection(2, 11, 2, 11));
    editor.type('TYPING');
    expect(value(), 'hello\nhallohelloTYPING');

    answer();
    await pumpEventQueue();
    expect(value(), 'I came latehello\nhallohelloTYPING');
    expect(editor.selection, const Selection(2, 17, 2, 17));
  });

  // additional edit come late and are AFTER the selection -> cancel
  test(
    'resolve additionalTextEdits async when needed (simple conflict)',
    () async {
      final (calls, answer) = provideLate(
        const TextReplacement(Range(1, 6, 1, 6), 'I came late'),
      );
      setUpText('', const Position(1, 1));
      await trigger();
      accept();
      // insertText happens sync!
      expect(value(), 'hello');
      expect(calls(), 1);

      answer();
      await pumpEventQueue();
      expect(value(), 'hello');
    },
  );

  // additional edit come late and are AFTER the position at which the user typed -> cancelled
  test('resolve additionalTextEdits async when needed (conflict)', () async {
    final (calls, answer) = provideLate(
      const TextReplacement(Range(1, 2, 1, 2), 'I came late'),
    );
    setUpText('hello\nhallo', const Position(2, 6));
    await trigger();
    accept();
    // insertText happens sync!
    expect(value(), 'hello\nhallohello');
    expect(calls(), 1);

    // additional edits happened after a litte wait
    editor
      ..position = const Position(1, 1)
      ..type('TYPING');
    expect(value(), 'TYPINGhello\nhallohello');

    answer();
    await pumpEventQueue();
    expect(value(), 'TYPINGhello\nhallohello');
    expect(editor.selection, const Selection(1, 7, 1, 7));
  });

  test('resolve additionalTextEdits async when needed (cancel)', () async {
    final answer = Completer<void>();
    provide(
      (_, position) => [
        for (final text in ['hello', 'hallo'])
          item('let', insertText: text, range: .fromPositions(position)),
      ],
      (item, _) async {
        await answer.future;
        return withEdits(item, const [
          TextReplacement(Range(1, 2, 1, 2), 'additionalTextEdits'),
        ]);
      },
    );
    setUpText('abc', const Position(1, 1));
    await trigger();
    accept(keepsAlternatives: true);
    // insertText happens sync!
    expect(value(), 'helloabc');

    // next
    controller.acceptNextAlternative();

    // resolve additional edits (MUST be cancelled)
    answer.complete();
    await pumpEventQueue();

    // next suggestion used
    expect(value(), 'halloabc');
  });

  test('Completion edits are applied inconsistently when additionalTextEdits and textEdit start at the same offset #143888', () async {
    provide(
      (_, position) => [
        item(
          'MyClassName',
          kind: .text,
          range: .fromPositions(position),
          edits: [
            TextReplacement(
              .fromPositions(position),
              'import "my_class.txt";\n',
            ),
          ],
        ),
      ],
    );
    await trigger();
    accept(keepsAlternatives: true);
    // insertText happens sync!
    expect(value(), 'import "my_class.txt";\nMyClassName');
  });

  /// The words, which replace that in front of the cursor.
  void provideWords(List<(String label, String? sortText)> words) =>
      provide((text, position) {
        final word = text.getWordUntilPosition(position);
        return [
          for (final (label, sortText) in words)
            item(
              label,
              kind: .text,
              sortText: sortText,
              range: Range(
                position.lineNumber,
                word.startColumn,
                position.lineNumber,
                word.endColumn,
              ),
            ),
        ];
      });

  test('Pressing enter on autocomplete should always apply the selected dropdown completion, not a different, hidden one #161883', () async {
    provideWords([('filterBankSize', 'a'), ('filter', 'b')]);
    setUpText('filte', const Position(1, 6));
    expect((await trigger()).items.labels, ['filterBankSize', 'filter']);

    // now filter "overtakes" filterBankSize because it is fully matched
    editor.type('r');
    expect(editor.selection, const Selection(1, 7, 1, 7));
    controller.acceptSelected();
    expect(value(), 'filter');
  });

  test('Fast autocomple typing selects the previous autocomplete suggestion, #71795', () async {
    provideWords([
      for (final word in ['false', 'float', 'for', 'foreach']) (word, null),
    ]);
    setUpText('f', const Position(1, 2));
    expect((await trigger()).items.labels, [
      'false', 'float', 'for', 'foreach', //
    ]);

    // filters`false` and `float`
    editor.type('o');
    expect(editor.selection, const Selection(1, 3, 1, 3));
    controller.acceptSelected();
    expect(value(), 'for');
  });

  test('Ranges where additionalTextEdits are applied are not appropriate when characters are typed #177591', () async {
    provide(
      (_, position) => [
        item(
          'aaa',
          range: .fromPositions(position),
          edits: [
            TextReplacement(.fromPositions(position.delta(0, 10)), 'aaa'),
          ],
        ),
      ],
    );
    for (final typed in ['', 'aa']) {
      setUpText('123456789123456789', const Position(1, 1));
      expect((await trigger()).items.labels, ['aaa']);
      editor.type(typed);
      controller.acceptSelected();
      expect(value(), 'aaa1234567891aaa23456789');
    }
  });
}
