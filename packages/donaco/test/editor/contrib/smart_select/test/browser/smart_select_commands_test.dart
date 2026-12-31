import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';
import '../../../../test/common/modes/test_language_configuration_service.dart';
import '../../../../test/common/test_text_model.dart';

/// Answers with [_answer], and notes what it is asked.
class _Provider(final ProviderResult<List<List<Range>>> Function() _answer)
    implements ISelectionRangeProvider {
  final asked = <List<Position>>[];

  @override
  ProviderResult<List<List<Range>>> provideSelectionRanges(
    ITextModel model,
    List<Position> positions,
    CancellationToken token,
  ) {
    asked.add(positions);
    return _answer();
  }
}

void main() {
  const expand = SmartSelectCommands.expand;
  const shrink = SmartSelectCommands.shrink;
  const brackets = LanguageConfiguration(brackets: [(open: '(', close: ')')]);

  void withEditor(
    String text,
    void Function(TestCodeEditor editor) callback, {
    EditorOptions? options,
  }) => withTestCodeEditor(
    text,
    callback,
    options: options,
    languageId: 'test',
    configuration: brackets,
  );

  /// The texts that [command] selects, until it selects the same again.
  List<String> texts(TestCodeEditor editor, SimpleEditorCommand command) {
    final result = <String>[];
    while (true) {
      final before = editor.selection;
      command.execute(editor);
      if (editor.selection == before) return result;
      result.add(editor.model.getValueInRange(editor.selection));
    }
  }

  _Provider register(
    TestCodeEditor editor,
    ProviderResult<List<List<Range>>> Function() answer,
  ) {
    final provider = _Provider(answer);
    editor.languageFeatures.selectionRange.register(
      const LanguageFilter(language: '*'),
      provider,
    );
    return provider;
  }

  /// An editor that is there until the end of the test.
  TestCodeEditor createEditor(String text) {
    final configurations = TestLanguageConfigurationService();
    addTearDown(configurations.dispose);
    final model = createTextModel(
      text,
      languageConfigurationService: configurations,
    );
    addTearDown(model.dispose);
    final editor = TestCodeEditor(model, configurations);
    addTearDown(editor.dispose);
    return editor;
  }

  group('Expand and shrink', () {
    test('go from step to step and back to the cursor', () {
      withEditor('x\n  f(fooBar)\ny', (editor) {
        editor.position = const Position(2, 6);
        expect(texts(editor, expand), [
          'foo',
          'fooBar',
          '(fooBar)',
          'f(fooBar)',
          '  f(fooBar)',
          'x\n  f(fooBar)\ny',
        ]);
        expect(texts(editor, shrink), [
          '  f(fooBar)',
          'f(fooBar)',
          '(fooBar)',
          'fooBar',
          'foo',
          '',
        ]);
        expect(editor.selection, const Selection(2, 6, 2, 6));
      });
    });

    test('leave out what the options leave out', () {
      withEditor(
        'x\n  fooBar',
        options: EditorOptions(
          smartSelect: const EditorSmartSelectOptions(
            selectLeadingAndTrailingWhitespace: false,
            selectSubwords: false,
          ),
        ),
        (editor) {
          editor.position = const Position(2, 4);
          expect(texts(editor, expand), ['fooBar', 'x\n  fooBar']);
        },
      );
    });

    test('begin with what is selected already, and come back to it', () {
      withEditor('foo bar', (editor) {
        const start = Selection(1, 3, 1, 2);
        editor.selection = start;
        expand.execute(editor);
        expect(editor.selection, const Selection(1, 1, 1, 4));
        shrink.execute(editor);
        // It goes forward now, as in VS Code.
        expect(editor.selection, const Selection(1, 2, 1, 3));
      });
    });

    test('have steps of its own for each cursor', () {
      withEditor('foo (bar)', (editor) {
        editor.selections = const [
          Selection(1, 2, 1, 2),
          Selection(1, 7, 1, 7),
        ];
        expand.execute(editor);
        const words = [Selection(1, 1, 1, 4), Selection(1, 6, 1, 9)];
        expect(editor.selections, words);
        // The whole text is around both.
        expand.execute(editor);
        expect(editor.selections, const [Selection(1, 1, 1, 10)]);
      });
    });

    test('begin anew after another cursor or another text', () {
      withEditor('foo bar', (editor) {
        editor.position = const Position(1, 2);
        expand.execute(editor);
        editor.position = const Position(1, 6);
        shrink.execute(editor);
        expect(editor.selection, const Selection(1, 6, 1, 6));
        expand.execute(editor);
        expect(editor.selection, const Selection(1, 5, 1, 8));

        editor.model.pushEditOperations(null, const [
          SingleEditOperation(range: Range(1, 1, 1, 4), text: 'abc'),
        ], null);
        expect(editor.selection, const Selection(1, 5, 1, 8));
        shrink.execute(editor);
        expect(editor.selection, const Selection(1, 5, 1, 8));
      });
    });

    test('need no text that can be changed, and scroll nothing', () {
      withEditor('foo', options: EditorOptions(readOnly: true), (editor) {
        expand.execute(editor);
        expect(editor.selection, const Selection(1, 1, 1, 4));
        expect(editor.viewModel.revealed, isEmpty);
      });
    });
  });

  group('A provider', () {
    test('takes the place of the brackets', () {
      withEditor('(a b)', (editor) {
        final provider = register(
          editor,
          () => const [
            [Range(1, 2, 1, 5), Range(1, 4, 1, 4), Range(1, 1, 1, 2)],
          ],
        );
        editor.position = const Position(1, 2);
        expect(texts(editor, expand), ['a', 'a b', '(a b)']);
        // Once for all steps.
        expect(provider.asked, const [
          [Position(1, 2)],
        ]);
      });
    });

    test('that has nothing, or not one list for each cursor, is left out', () {
      withEditor('foo bar', (editor) {
        register(editor, () => null);
        register(editor, () => const []);
        expect(texts(editor, expand), ['foo', 'foo bar']);
      });
    });

    test('that fails does not hold the others', () async {
      final errors = <Object>[];
      final previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
      late final Future<void> done;
      withEditor('foo bar baz', (editor) {
        register(editor, () => throw StateError('now'));
        register(
          editor,
          () => const [
            [Range(1, 1, 1, 8)],
          ],
        );
        expect(texts(editor, expand), ['foo', 'foo bar', 'foo bar baz']);
        register(editor, () => Future.error(StateError('later')));
        editor.position = const Position(1, 6);
        done = expand.execute(editor).completion!;
      });
      await done;
      expect(errors, hasLength(3)); // The first one was asked twice.
    });

    test('can answer later', () async {
      final editor = createEditor('foo bar');
      register(
        editor,
        () async => const [
          [Range(1, 1, 1, 6)],
        ],
      );
      final (:status, :completion) = expand.execute(editor);
      expect(status, CommandStatus.ran);
      expect(editor.selection, const Selection(1, 1, 1, 1));
      await completion;
      expect(editor.selection, const Selection(1, 1, 1, 4));
      // It is known now.
      expect(expand.execute(editor).completion, null);
      expect(editor.selection, const Selection(1, 1, 1, 6));
    });

    test('that is slow does not lose a command', () async {
      for (final (second, expected) in const [
        (expand, Selection(1, 1, 1, 7)),
        (shrink, Selection(1, 2, 1, 2)),
      ]) {
        final editor = createEditor('fooBar baz');
        editor.position = const Position(1, 2);
        final answer = Completer<List<List<Range>>?>();
        register(editor, () => answer.future);
        final completions = [
          expand.execute(editor).completion!,
          second.execute(editor).completion!,
        ];
        answer.complete(null);
        await Future.wait(completions);
        expect(editor.selection, expected);
      }
    });

    test('that answers too late is not heard', () async {
      for (final change in <void Function(TestCodeEditor editor)>[
        (editor) => editor.position = const Position(1, 6),
        (editor) => editor.model.setValue('foo baz'),
        (editor) => editor.viewModel.dispose(),
      ]) {
        final editor = createEditor('foo bar');
        final answer = Completer<List<List<Range>>>();
        register(editor, () => answer.future);
        final completion = expand.execute(editor).completion;
        change(editor);
        final before = editor.viewModel.isDisposed ? null : editor.selection;
        answer.complete(const [
          [Range(1, 1, 1, 8)],
        ]);
        await completion;
        if (before != null) expect(editor.selection, before);
      }
    });
  });

  test('an editor has them, and their keys', () {
    expect(
      [for (final command in SmartSelectCommands.all) command.id],
      [
        'editor.action.smartSelect.expand',
        'editor.action.smartSelect.shrink',
        'editor.action.smartSelect.grow',
      ],
    );
    withEditor('foo', (editor) {
      SmartSelectCommands.all.last.execute(editor, null);
      expect(editor.selection, const Selection(1, 1, 1, 4));
    });
    expect(
      EditorServices.defaultKeyBindings,
      containsAll(SmartSelectCommands.keyBindings),
    );
    for (final (command, key) in const [
      (expand, KeyCode.rightArrow),
      (shrink, KeyCode.leftArrow),
    ]) {
      final KeyBinding(:keys, :mac, :linux, :weight) = SmartSelectCommands
          .keyBindings
          .singleWhere((binding) => binding.command == command);
      expect((linux, weight), (null, KeyBindingWeight.editorContrib));
      expect(keys, [KeyPress(key, shift: true, alt: true)]);
      expect(mac, [
        KeyPress(key, ctrlCmd: true, winCtrl: true, shift: true),
        KeyPress(key, winCtrl: true, shift: true),
      ]);
    }
  });
}
