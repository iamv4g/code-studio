// What upstream has no tests for: when the marks come and go, in which editors they are,
// and the way from one to the next.
import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/key_binding.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/timers.dart';
import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';
import 'highlight_providers.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  const any = LanguageFilter(language: '*');

  /// Only with these marks, as the other parts have timers and decorations of their own.
  EditorServices createServices({void Function(String message)? announce}) =>
      createTestServices(
        announce: announce ?? (_) {},
        contributions: const [WordHighlighter.contribution],
      );

  CodeEditor create(
    String text, {
    EditorServices? services,
    EditorOptions? options,
    ITextModel? model,
    bool hasFocus = true,
    int linesInView = 10,
  }) {
    final editor = createWholeEditor(
      text,
      services: services ?? createServices(),
      options: options,
      model: model,
      linesInView: linesInView,
    );
    if (hasFocus) {
      editor.viewModel
        ..hasFocus = true
        ..hasWidgetFocus = true;
    }
    return editor;
  }

  /// The line and the column where each mark begins that [editor] shows.
  List<(int, int)> marks(CodeEditor editor) => [
    for (final ModelDecoration(:options, :range)
        in editor.text.getAllDecorations(ownerId: editor.id))
      if (options.description.startsWith('word-highlight'))
        (range.startLineNumber, range.startColumn),
  ]..sort((a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1));

  WordHighlighter of(CodeEditor editor) => WordHighlighter.of(editor)!;

  void moveByHand(
    CodeEditor editor,
    Selection selection, {
    CursorChangeReason reason = .explicit,
    String source = 'keyboard',
  }) => editor.viewModel.setSelections(source, [selection], reason);

  /// Registers what a test finds, and returns how often it was asked.
  List<Position> Function() provide(
    EditorServices services,
    FutureOr<List<DocumentHighlight>?> Function(ITextModel text) highlights, {
    LanguageSelector selector = any,
  }) {
    final calls = <Position>[];
    services.languageFeatures.documentHighlight.register(
      selector,
      TestHighlights((text, position, _) {
        calls.add(position);
        return highlights(text);
      }),
    );
    return () => calls;
  }

  const foos = [(1, 1), (1, 9), (2, 5)];
  const text = 'foo bar foo\nbar foo foob Foo';

  group('The marks', () {
    test('come after a pause, and nothing runs at rest', () {
      withTimers((timers) {
        final editor = create(text, hasFocus: false);
        expect(timers.activeCount, 0);
        editor.viewModel.hasFocus = true;
        timers.elapse(50);
        expect(marks(editor), foos);
        expect(timers.activeCount, 0);

        moveByHand(editor, const Selection(1, 5, 1, 5));
        timers.elapse(49);
        expect(marks(editor), foos);
        timers.elapse(1);
        expect(marks(editor), [(1, 5), (2, 1)]);
        expect(timers.activeCount, 0);
        expect(of(editor).hasMarks, isTrue);

        // Another place with the same changes nothing.
        var changes = 0;
        editor.text.onDidChangeDecorations.listen((_) => changes++);
        moveByHand(editor, const Selection(2, 3, 2, 3));
        timers.elapse(50);
        expect(changes, 0);

        // And where nothing is, there are none.
        editor.position = const Position(1, 1);
        timers.elapse(50);
        expect(marks(editor), foos);
        editor.updateOptions(EditorOptions(occurrencesHighlight: .off));
        expect(marks(editor), isEmpty);
        editor.position = const Position(1, 5);
        expect(timers.activeCount, 0);
      });
    });

    test('have the look of what is done with the symbol', () {
      final services = createServices();
      provide(
        services,
        (_) => const [
          DocumentHighlight(Range(1, 1, 1, 4)),
          DocumentHighlight(Range(1, 5, 1, 8), kind: .write),
          DocumentHighlight(Range(1, 9, 1, 12), kind: .text),
        ],
      );
      final editor = create(text, services: services);
      of(editor).trigger();
      expect(
        [
          for (final ModelDecoration(:options) in editor.text.getAllDecorations(
            ownerId: editor.id,
          ))
            ?options.className,
        ],
        ['wordHighlight', 'wordHighlightStrong', 'wordHighlightText'],
      );
    });

    test('are for a word, or a selection inside of it', () {
      final editor = create('foo bar foo\nfoo');
      void expectMarks(Selection selection, List<(int, int)> expected) {
        editor.selection = selection;
        of(editor).trigger();
        expect(marks(editor), expected, reason: '$selection');
      }

      const all = [(1, 1), (1, 9), (2, 1)];
      for (final (selection, expected) in const [
        (Selection(1, 1, 1, 4), all),
        (Selection(1, 4, 1, 1), all),
        (Selection(1, 2, 1, 3), all),
        (Selection(1, 1, 1, 5), <(int, int)>[]),
        (Selection(1, 4, 1, 4), all),
        (Selection(1, 9, 2, 1), <(int, int)>[]),
        (Selection(2, 4, 2, 1), all),
      ]) {
        expectMarks(selection, expected);
      }
      editor.text.setValue('foo , foo');
      expectMarks(const Selection(1, 1, 1, 1), [(1, 1), (1, 7)]);
      expectMarks(const Selection(1, 5, 1, 5), []);
    });

    test('go when the text changes, until the cursor moves again', () {
      withTimers((timers) {
        final editor = create(text);
        timers.elapse(50);
        expect(marks(editor), foos);
        editor.type('x');
        expect(marks(editor), isEmpty);
        expect(timers.activeCount, 0);
        moveByHand(editor, const Selection(1, 10, 1, 10));
        timers.elapse(50);
        expect(marks(editor), [(1, 10), (2, 5)]);
        // Also by somebody else
        editor.text.applyEdits([
          const .new(range: Range(2, 9, 2, 9), text: 'x'),
        ]);
        expect(marks(editor), isEmpty);
      });
    });

    test('stay in the output of a program that goes on', () {
      withTimers((timers) {
        final services = createServices();
        final output = services.createText(
          text,
          uri: ResourceUri.parse('output:tasks'),
        );
        final editor = create('', services: services, model: output);
        timers.elapse(50);
        output.applyEdits([
          const .new(range: Range(2, 17, 2, 17), text: '\nfoo'),
        ]);
        expect(marks(editor), foos);
        CodeEditor other() =>
            create('', services: services, model: output, hasFocus: false);
        expect(marks(other()), foos);
        // The same word is looked for again if its mark is not there any more.
        editor.position = const Position(3, 2);
        timers.elapse(50);
        expect(marks(editor), [...foos, (3, 1)]);

        // Marks go with what is written before them. Who shows the text only now does not
        // get old places.
        output.applyEdits([const .new(range: Range(1, 1, 1, 1), text: 'x\n')]);
        expect(marks(editor), [(2, 1), (2, 9), (3, 5), (4, 1)]);
        expect(marks(other()), isEmpty);
        output.setValue(text);
        expect(marks(editor), isEmpty);
      });
    });

    test('are looked for again when an output has more before and behind', () {
      withTimers((timers) {
        final services = createServices();
        final output = services.createText(
          'foo',
          uri: ResourceUri.parse('output:tasks'),
        );
        final editor = create('', services: services, model: output);
        timers.elapse(50);
        output
          ..applyEdits([const .new(range: Range(1, 1, 1, 1), text: 'bar\n')])
          ..applyEdits([const .new(range: Range(2, 4, 2, 4), text: ' bar')]);
        expect(marks(editor), [(2, 1)]);
        // Another word, at the place where the first one was
        editor.position = const Position(1, 2);
        timers.elapse(100);
        expect(marks(editor), [(1, 1), (2, 5)]);
      });
    });

    test('come in an output that grows while they wait', () {
      withTimers((timers) {
        final services = createServices();
        final output = services.createText(
          text,
          uri: ResourceUri.parse('output:tasks'),
        );
        final editor = create(
          '',
          services: services,
          model: output,
          options: EditorOptions(occurrencesHighlightDelay: 200),
        );
        // Each of them tells of the change.
        final other = create(
          '',
          services: services,
          model: output,
          hasFocus: false,
        );
        timers.elapse(50);
        output.applyEdits([
          const .new(range: Range(2, 17, 2, 17), text: '\nx'),
        ]);
        timers.elapse(200);
        expect(marks(editor), foos);
        expect(marks(other), foos);

        // Not when the places may be others
        editor.position = const Position(1, 6);
        timers.elapse(50);
        output.applyEdits([const .new(range: Range(1, 1, 1, 1), text: 'x')]);
        expect(timers.activeCount, 0);
        expect(marks(editor), isEmpty);
      });
    });

    test('come at once when the user asks for them', () {
      withTimers((timers) {
        final services = createServices();
        final calls = provide(
          services,
          (_) => const [DocumentHighlight(Range(1, 1, 1, 4))],
          selector: const LanguageFilter(language: 'plaintext'),
        );
        final editor = create(
          text,
          services: services,
          options: EditorOptions(occurrencesHighlightDelay: 2000),
        );
        timers.elapse(100);
        expect(marks(editor), isEmpty);
        // Also those that wait already, for which nobody is asked again
        of(editor).trigger();
        expect(marks(editor), [(1, 1)]);
        expect(calls(), hasLength(1));
        editor.position = const Position(1, 6);
        of(editor).trigger();
        expect(marks(editor), [(1, 1)]);
        expect(calls(), hasLength(2));
        expect(timers.activeCount, 0);
      });
    });

    test('are looked for again when the user asks and there were none', () {
      final services = createServices();
      List<DocumentHighlight>? found = const [];
      final calls = provide(services, (_) => found);
      final editor = create(text, services: services);
      of(editor).trigger();
      expect(marks(editor), isEmpty);
      found = const [DocumentHighlight(Range(1, 1, 1, 4))];
      editor.position = const Position(1, 2);
      of(editor).trigger();
      expect(marks(editor), [(1, 1)]);
      of(editor).trigger();
      expect(calls(), hasLength(2));
    });

    test('go when the cursor moves with no gesture of the user', () {
      withTimers((timers) {
        final editor = create(text);
        timers.elapse(50);
        moveByHand(editor, const Selection(1, 2, 1, 2), reason: .notSet);
        expect(marks(editor), foos);
        timers.elapse(50);
        expect(marks(editor), isEmpty);
        // The last move counts.
        moveByHand(editor, const Selection(1, 1, 1, 1));
        moveByHand(editor, const Selection(1, 2, 1, 2), reason: .notSet);
        expect(timers.activeCount, 0);
        moveByHand(editor, const Selection(1, 1, 1, 1));
        timers.elapse(50);
        moveByHand(editor, const Selection(1, 2, 1, 2), reason: .notSet);
        moveByHand(editor, const Selection(1, 1, 1, 1));
        timers.elapse(100);
        expect(marks(editor), foos);
      });
    });

    test('come back with a text that is shown again', () {
      withTimers((timers) {
        final services = createServices();
        final other = services.createText('a b a');
        addTearDown(other.dispose);
        final editor = create(text, services: services);
        final own = editor.text;
        editor.position = const Position(1, 6);
        timers.elapse(100);
        final state = editor.saveViewState();

        editor.setText(other);
        timers.elapse(100);
        expect(marks(editor), [(1, 1), (1, 5)]);
        editor
          ..setText(own)
          ..restoreViewState(state);
        timers.elapse(100);
        expect(marks(editor), [(1, 5), (2, 1)]);
      });
    });

    test('are not there in a text that is too large', () {
      withTimers((timers) {
        final editor = create('foo foo${'\n' * 300001}');
        editor.position = const Position(1, 2);
        timers.elapse(50);
        expect(marks(editor), isEmpty);
      });
    });

    test('wait for the option', () {
      withTimers((timers) {
        final editor = create(
          text,
          options: EditorOptions(occurrencesHighlightDelay: 200),
        );
        timers.elapse(249);
        expect(marks(editor), isEmpty);
        timers.elapse(1);
        expect(marks(editor), foos);
        // Those of before do not wait.
        editor.position = const Position(1, 5);
        timers.elapse(50);
        expect(marks(editor), isEmpty);
        // To go on in the same word does not begin again.
        editor.position = const Position(1, 6);
        timers.elapse(200);
        expect(marks(editor), [(1, 5), (2, 1)]);
        editor
          ..position = const Position(1, 1)
          ..updateOptions(EditorOptions(occurrencesHighlightDelay: 0));
        timers.elapse(50);
        expect(marks(editor), foos);
        expect(timers.activeCount, 0);
      });
    });

    test('wait for the shortest delay, and come in one change', () {
      withTimers((timers) {
        final editor = create(
          text,
          options: EditorOptions(occurrencesHighlightDelay: 1),
        );
        timers.elapse(50);
        expect(marks(editor), isEmpty);
        timers.elapse(1);
        expect(marks(editor), foos);

        var changes = 0;
        editor.position = const Position(1, 6);
        editor.text.onDidChangeDecorations.listen((_) => changes++);
        of(editor).trigger();
        expect(marks(editor), [(1, 5), (2, 1)]);
        expect(changes, 1);
      });
    });

    test('that wait do not come after a change', () {
      withTimers((timers) {
        final editor = create(
          text,
          options: EditorOptions(occurrencesHighlightDelay: 200),
        );
        timers.elapse(50);
        expect(timers.activeCount, 1);
        editor.type('x');
        expect(timers.activeCount, 0);
        timers.elapse(1000);
        expect(marks(editor), isEmpty);
      });
    });

    test('follow the options at once', () {
      final services = createServices();
      final calls = provide(
        services,
        (_) => const [DocumentHighlight(Range(1, 9, 1, 12))],
      );
      final editor = create(
        text,
        services: services,
        options: EditorOptions(occurrencesHighlight: .off),
      );
      expect(calls(), isEmpty);
      editor.updateOptions(EditorOptions(occurrencesHighlight: .singleFile));
      expect(marks(editor), [(1, 9)]);
      provide(services, (_) => const [DocumentHighlight(Range(1, 1, 1, 4))]);
      editor.updateOptions(
        EditorOptions(occurrencesHighlightFromAllProviders: true),
      );
      expect(marks(editor), [(1, 1), (1, 9)]);
      // Another option is no reason to ask again.
      editor.updateOptions(EditorOptions(readOnly: true));
      expect(calls(), hasLength(2));
    });

    test('of an option count more than a move that waits', () {
      withTimers((timers) {
        final editor = create(text);
        timers.elapse(50);
        moveByHand(editor, const Selection(1, 2, 1, 2), reason: .notSet);
        editor.updateOptions(
          EditorOptions(occurrencesHighlightFromAllProviders: true),
        );
        expect(timers.activeCount, 0);
        expect(marks(editor), foos);
      });
    });
  });

  group('An answer that comes late', () {
    late EditorServices services;
    late Completer<List<DocumentHighlight>?> pending;
    late List<Position> Function() calls;
    setUp(() {
      services = createServices();
      pending = Completer();
      calls = provide(services, (_) => pending.future);
    });

    Future<void> answer([int column = 1]) {
      pending.complete([DocumentHighlight(Range(1, column, 1, column + 3))]);
      return pumpEventQueue();
    }

    test('is shown, and until then nothing', () async {
      final editor = create(text, services: services);
      of(editor).trigger();
      expect(marks(editor), isEmpty);
      // In the same word it is the same question.
      editor.position = const Position(1, 2);
      of(editor).trigger();
      expect(calls(), [const Position(1, 1)]);
      await answer();
      expect(marks(editor), [(1, 1)]);

      pending = Completer();
      editor.position = const Position(1, 6);
      of(editor).trigger();
      expect(marks(editor), isEmpty);
      await answer(5);
      expect(marks(editor), [(1, 5)]);
    });

    test('is dropped after a change, a move and the end', () async {
      for (final act in <void Function(CodeEditor)>[
        (editor) => editor.type('x'),
        (editor) =>
            editor.updateOptions(EditorOptions(occurrencesHighlight: .off)),
        (editor) => editor.viewModel
          ..hasFocus = false
          ..hasWidgetFocus = false,
        (editor) {
          editor.position = const Position(1, 4);
          editor.selection = const Selection(1, 1, 2, 1);
          of(editor).trigger();
        },
        (editor) => editor.setText(null),
        (editor) => editor.dispose(),
      ]) {
        pending = Completer();
        final model = services.createText(text);
        final editor = create('', services: services, model: model);
        of(editor).trigger();
        act(editor);
        await answer();
        expect(
          model.getAllDecorations().where(
            (it) => it.options.description.startsWith('word-highlight'),
          ),
          isEmpty,
        );
        // It would still have the focus.
        editor.dispose();
      }
    });

    test('leaves no timer behind when it does not come', () {
      withTimers((timers) {
        final editor = create(
          text,
          services: services,
          options: EditorOptions(occurrencesHighlightDelay: 100),
        );
        of(editor).trigger();
        timers.elapse(100);
        expect(marks(editor), isEmpty);
        expect(timers.activeCount, 0);
      });
    });
  });

  group('With several editors', () {
    late EditorServices services;
    setUp(() => services = createServices());

    test('each that shows the text has the marks, unless they are off', () {
      final model = services.createText(text);
      final editor = create('', services: services, model: model);
      CodeEditor other([EditorOptions? options]) => create(
        '',
        services: services,
        model: model,
        options: options,
        hasFocus: false,
      );
      final before = other();
      final off = other(EditorOptions(occurrencesHighlight: .off));
      final unrelated = create(text, services: services, hasFocus: false);
      of(editor).trigger();
      expect(marks(editor), foos);
      expect(marks(before), foos);
      expect(marks(off), isEmpty);
      expect(marks(unrelated), isEmpty);
      // Who comes later too
      expect(marks(other()), foos);
      unrelated.text.dispose();
      unrelated.setText(model);
      expect(marks(unrelated), foos);
      off.updateOptions(EditorOptions(occurrencesHighlight: .singleFile));
      expect(marks(off), foos);

      // They are those of the editor in which the user is.
      off.updateOptions(EditorOptions(occurrencesHighlight: .off));
      expect(marks(off), isEmpty);
      expect(marks(editor), foos);
      editor.dispose();
      expect(marks(before), isEmpty);
    });

    test('a change of another text takes no marks away', () {
      final editor = create(text, services: services);
      final other = create(text, services: services, hasFocus: false);
      of(editor).trigger();
      other.text.applyEdits([const .new(range: Range(1, 1, 1, 1), text: 'x')]);
      expect(marks(editor), foos);
      // Nor do its cursors
      withTimers((timers) {
        moveByHand(other, const Selection(1, 2, 1, 2), reason: .notSet);
        moveByHand(other, const Selection(1, 6, 1, 6));
        expect(timers.activeCount, 0);
        other.updateOptions(EditorOptions(occurrencesHighlight: .off));
        other.setText(null);
        expect(marks(editor), foos);
      });
    });

    test('the marks go with the focus, and not if another editor has it', () {
      withTimers((timers) {
        final editor = create(text, services: services);
        final other = create('a foo a', services: services, hasFocus: false);
        timers.elapse(50);
        // The find box has it.
        editor.viewModel.hasFocus = false;
        expect(marks(editor), foos);
        other.viewModel.hasWidgetFocus = true;
        editor.viewModel.hasWidgetFocus = false;
        expect(marks(editor), foos);
        other.viewModel.hasFocus = true;
        timers.elapse(50);
        expect(marks(editor), isEmpty);
        expect(marks(other), [(1, 1), (1, 7)]);
        other.viewModel
          ..hasFocus = false
          ..hasWidgetFocus = false;
        expect(marks(other), isEmpty);
        // Without it a move brings none.
        other.position = const Position(1, 1);
        of(other).trigger();
        expect(timers.activeCount, 0);
        expect(marks(other), isEmpty);
      });
    });

    test('the marks go with the focus that was in one without any', () {
      withTimers((timers) {
        for (final leave in <void Function(CodeEditor)>[
          (it) => it.viewModel
            ..hasFocus = false
            ..hasWidgetFocus = false,
          (it) => it.dispose(),
        ]) {
          for (final mode in [
            OccurrencesHighlight.off,
            OccurrencesHighlight.singleFile,
          ]) {
            final editor = create(text, services: services);
            timers.elapse(100);
            expect(marks(editor), foos);
            final other = create(
              'x',
              services: services,
              options: EditorOptions(occurrencesHighlight: mode),
            );
            editor.viewModel
              ..hasFocus = false
              ..hasWidgetFocus = false;
            expect(marks(editor), foos);
            leave(other);
            expect(marks(editor), isEmpty, reason: '$mode');
            editor.dispose();
            other.dispose();
          }
        }
      });
    });

    test('the marks go when the user types in another one', () {
      withTimers((timers) {
        final editor = create(text, services: services);
        timers.elapse(100);
        final other = create('', services: services);
        editor.viewModel
          ..hasFocus = false
          ..hasWidgetFocus = false;
        // Sooner than they would be looked for there
        other.type('x');
        expect(marks(editor), foos);
        timers.elapse(100);
        expect(marks(editor), isEmpty);
        expect(timers.activeCount, 0);
      });
    });

    test('the marks go when the one with the focus loses its text', () {
      withTimers((timers) {
        final editor = create(text, services: services);
        timers.elapse(100);
        final other = create('x', services: services);
        editor.viewModel
          ..hasFocus = false
          ..hasWidgetFocus = false;
        other.setText(null);
        timers.elapse(100);
        expect(marks(editor), isEmpty);
        expect(timers.activeCount, 0);
      });
    });

    test('who is in the marks of another editor takes them over', () {
      final model = services.createText(text);
      final editor = create('', services: services, model: model);
      final other = create('', services: services, model: model);
      of(editor).trigger();
      other.position = const Position(2, 6);
      of(other).trigger();
      editor.dispose();
      expect(marks(other), foos);
      other.type('x');
      expect(marks(other), isEmpty);
    });

    group('and multiFile', () {
      final multiFile = EditorOptions(occurrencesHighlight: .multiFile);

      test('the others lose their marks with the option', () {
        final editor = create(text, services: services, options: multiFile);
        final other = create(
          'a foo',
          services: services,
          options: multiFile,
          hasFocus: false,
        );
        of(editor).trigger();
        expect(marks(other), [(1, 3)]);
        // The focus is in the find box.
        editor.viewModel.hasFocus = false;
        for (final it in [editor, other]) {
          it.updateOptions(EditorOptions(occurrencesHighlight: .singleFile));
        }
        expect(marks(editor), foos);
        expect(marks(other), isEmpty);
      });

      test('the word is marked in all texts', () {
        final editor = create(text, services: services, options: multiFile);
        final other = create('a foo', services: services, hasFocus: false);
        final twin = create(
          '',
          services: services,
          model: other.text,
          hasFocus: false,
        );
        final off = create(
          'foo',
          services: services,
          options: EditorOptions(occurrencesHighlight: .off),
          hasFocus: false,
        );
        of(editor).trigger();
        expect(marks(editor), foos);
        expect(marks(other), [(1, 3)]);
        expect(marks(twin), [(1, 3)]);
        expect(marks(off), isEmpty);

        // A change of one of them counts for all.
        other.text.applyEdits([
          const .new(range: Range(1, 1, 1, 1), text: 'x'),
        ]);
        expect(marks(editor), isEmpty);
        expect(marks(twin), isEmpty);
        of(editor).trigger();
        expect(marks(other), [(1, 4)]);
        editor.updateOptions(EditorOptions(occurrencesHighlight: .singleFile));
        expect(marks(editor), foos);
        expect(marks(other), isEmpty);
      });

      test('a provider gets the texts that it is for, once', () {
        final languages = services.languages;
        addTearDown(
          languages.registerLanguage(const .new(id: 'other')).dispose,
        );
        final editor = create(text, services: services, options: multiFile);
        final other = services.createText('foo', language: 'other');
        for (var i = 0; i < 2; i++) {
          create('', services: services, model: other, hasFocus: false);
        }
        final plain = create('foo', services: services, hasFocus: false);
        final asked = <List<ITextModel>>[];
        void register(String language) =>
            services.languageFeatures.multiDocumentHighlight.register(
              any,
              _MultiHighlights(LanguageFilter(language: language), asked.add),
            );
        register('other');
        register('plaintext');
        of(editor).trigger();
        expect(asked, [
          [plain.text],
          [other],
        ]);
        // Nobody knew, so that the word is looked for.
        expect(marks(editor), foos);
        expect(marks(plain), [(1, 1)]);
      });

      test('a late answer is not for a text that has changed', () async {
        final editor = create(text, services: services, options: multiFile);
        final other = create(
          'foo',
          services: services,
          options: EditorOptions(occurrencesHighlight: .off),
          hasFocus: false,
        );
        final pending = Completer<Map<ResourceUri, List<DocumentHighlight>>>();
        services.languageFeatures.multiDocumentHighlight.register(
          any,
          _MultiHighlights(any, (_) {}, () => pending.future),
        );
        of(editor).trigger();
        // Nobody listens there, as they are off.
        other.text.applyEdits([
          const .new(range: Range(1, 1, 1, 1), text: 'x'),
        ]);
        const highlight = DocumentHighlight(Range(1, 1, 1, 4));
        pending.complete({
          editor.text.uri: const [highlight],
          other.text.uri: const [highlight],
        });
        await pumpEventQueue();
        expect(marks(editor), [(1, 1)]);
        other.updateOptions(EditorOptions(occurrencesHighlight: .singleFile));
        expect(marks(other), isEmpty);
      });
    });
  });

  group('A listener', () {
    test('that has others shown while an editor is made', () {
      final services = createServices();
      final model = services.createText(text);
      final editor = create('', services: services, model: model);
      of(editor).trigger();
      var isFirst = true;
      model.onDidChangeDecorations.listen((_) {
        if (!isFirst) return;
        isFirst = false;
        editor.position = const Position(1, 6);
        of(editor).trigger();
      });
      final other = create(
        '',
        services: services,
        model: model,
        hasFocus: false,
      );
      expect(marks(editor), [(1, 5), (2, 1)]);
      expect(marks(other), marks(editor));
    });

    test('that writes more into an output while the marks come', () {
      final services = createServices();
      final output = services.createText(
        text,
        uri: ResourceUri.parse('output:tasks'),
      );
      final editor = create('', services: services, model: output);
      final other = create(
        '',
        services: services,
        model: output,
        hasFocus: false,
      );
      var isFirst = true;
      output.onDidChangeDecorations.listen((_) {
        if (!isFirst) return;
        isFirst = false;
        output.applyEdits([
          const .new(range: Range(2, 17, 2, 17), text: '\nx'),
        ]);
      });
      of(editor).trigger();
      expect(marks(editor), foos);
      expect(marks(other), foos);
    });

    test('that changes the text while the marks come leaves none', () {
      final services = createServices();
      final model = services.createText(text);
      final editor = create('', services: services, model: model);
      final other = create(
        '',
        services: services,
        model: model,
        hasFocus: false,
      );
      var isFirst = true;
      model.onDidChangeDecorations.listen((_) {
        if (!isFirst) return;
        isFirst = false;
        model.applyEdits([const .new(range: Range(1, 1, 1, 1), text: 'foo ')]);
      });
      of(editor).trigger();
      expect(marks(editor), isEmpty);
      expect(marks(other), isEmpty);
    });

    test('that asks again while the marks go has the last word', () {
      final services = createServices();
      final model = services.createText(text);
      final editor = create('', services: services, model: model);
      final other = create(
        '',
        services: services,
        model: model,
        hasFocus: false,
      );
      of(editor).trigger();
      var isFirst = true;
      model.onDidChangeDecorations.listen((_) {
        if (!isFirst) return;
        isFirst = false;
        editor.position = const Position(1, 6);
        of(editor).trigger();
      });
      editor.selection = const Selection(1, 1, 2, 1);
      of(editor).trigger();
      expect(marks(editor), [(1, 5), (2, 1)]);
      expect(marks(other), [(1, 5), (2, 1)]);
    });
  });

  group('Of more places than can be marked', () {
    /// 3000 lines, each with the word at the same place.
    String many(String word) => List.filled(3000, 'a $word b').join('\n');

    (int, int, int) linesOf(CodeEditor editor) {
      final shown = marks(editor);
      return (shown.first.$1, shown.last.$1, shown.length);
    }

    void showLine(CodeEditor editor, int line) => editor.scrollTo(
      top: editor.viewModel.viewLayout
          .getVerticalOffsetForLineNumber(line)
          .toDouble(),
    );

    test('those around the lines in view are marked', () {
      final editor = create(many('foo'));
      showLine(editor, 2001);
      editor.position = const Position(2003, 4);
      of(editor).trigger();
      expect(linesOf(editor), (1507, 2505, 999));
    });

    test('a scroll brings marks, without a move of the cursor', () {
      final editor = create(many('foo'))..position = const Position(3, 4);
      of(editor).trigger();
      expect(linesOf(editor), (1, 999, 999));
      var changes = 0;
      editor.text.onDidChangeDecorations.listen((_) => changes++);
      showLine(editor, 900);
      expect(changes, 0);
      showLine(editor, 2001);
      expect(linesOf(editor), (1507, 2505, 999));
      expect(changes, 1);
      editor.updateOptions(EditorOptions(occurrencesHighlight: .off));
      showLine(editor, 1);
      expect(marks(editor), isEmpty);
    });

    test('a scroll changes nothing if all are marked', () {
      final editor = create(
        '${'bar\n' * 2001}${List.filled(999, 'foo').join('\n')}',
      );
      showLine(editor, 2500);
      editor.position = const Position(2500, 1);
      of(editor).trigger();
      expect(linesOf(editor), (2002, 3000, 999));
      var changes = 0;
      editor.text.onDidChangeDecorations.listen((_) => changes++);
      showLine(editor, 1);
      expect(changes, 0);
      // And the last one is before the first.
      WordHighlightCommands.previous.executeJson(
        editor..position = const Position(2002, 1),
      );
      expect(editor.position, const Position(3000, 1));
    });

    test('each editor marks those that it shows', () {
      final services = createServices();
      final editor = create(many('foo'), services: services)
        ..position = const Position(3, 4);
      final other = create(
        '',
        services: services,
        model: editor.text,
        hasFocus: false,
      );
      showLine(other, 2001);
      of(editor).trigger();
      expect(linesOf(editor), (1, 999, 999));
      expect(linesOf(other), (1507, 2505, 999));
      showLine(other, 2990);
      expect(linesOf(editor), (1, 999, 999));
      expect(linesOf(other), (2002, 3000, 999));
    });

    test('all texts are looked through', () {
      final services = createServices();
      final options = EditorOptions(occurrencesHighlight: .multiFile);
      final editor = create('foo', services: services, options: options);
      final other = create(
        many('foo'),
        services: services,
        options: options,
        hasFocus: false,
      );
      showLine(other, 2001);
      of(editor).trigger();
      expect(marks(editor), [(1, 1)]);
      expect(linesOf(other), (1507, 2505, 999));
    });

    test('what a provider knows is not cut off', () {
      final services = createServices();
      provide(
        services,
        (_) => [
          for (var line = 1; line <= 2000; line++)
            DocumentHighlight(Range(line, 3, line, 6)),
        ],
      );
      final editor = create(many('foo'), services: services);
      of(editor).trigger();
      expect(linesOf(editor), (1, 2000, 2000));
    });

    test('the commands go on in the text, and say no number', () {
      withTimers((timers) {
        final said = <String>[];
        final editor = create(
          many('foo'),
          services: createServices(announce: said.add),
        )..position = const Position(998, 4);
        timers.elapse(100);
        const next = WordHighlightCommands.next;
        const previous = WordHighlightCommands.previous;
        for (final (command, line) in const [
          (next, 999),
          (next, 1000),
          (next, 1001),
          (previous, 1000),
        ]) {
          command.executeJson(editor);
          expect(editor.position, Position(line, 3));
        }
        expect(said.toSet(), {"a foo b, for 'foo'"});
        editor.position = const Position(3000, 4);
        next.executeJson(editor);
        expect(editor.position, const Position(1, 3));
        previous.executeJson(editor);
        expect(editor.position, const Position(3000, 3));
        timers.elapse(100);
        expect(timers.activeCount, 0);
      });
    });

    test('the marks go with the cursor in a long line', () {
      for (final count in const [4000, 50000]) {
        final editor = create(List.filled(count, 'foo').join(' '))
          ..position = const Position(1, 8001);
        of(editor).trigger();
        for (var i = 0; i < 700; i++) {
          WordHighlightCommands.next.executeJson(editor);
        }
        expect(editor.position, const Position(1, 8001 + 2800));
        expect(marks(editor), hasLength(999));
        expect(marks(editor), contains((1, 8001 + 2800)));
      }
    });

    test('the commands go on beside a large fold without marks in view', () {
      final bars = List.filled(30, 'bar');
      final editor = create(
        ['foo', ...bars, ...List.filled(2000, 'foo'), ...bars].join('\n'),
      )..viewModel.setHiddenAreas(const [Range(32, 1, 2031, 1)]);
      of(editor).trigger();
      showLine(editor, 27);
      expect(marks(editor), isEmpty);
      const next = WordHighlightCommands.next;
      expect(next.canRun(editor), isTrue);
      next.executeJson(editor);
      expect(editor.position, const Position(32, 1));
      editor.updateOptions(EditorOptions(occurrencesHighlight: .off));
      expect(next.canRun(editor), isFalse);
    });

    test('what an output gets is marked when it comes into view', () {
      final services = createServices();
      final output = services.createText(
        many('foo'),
        uri: ResourceUri.parse('output:tasks'),
      );
      final editor = create('', services: services, model: output)
        ..position = const Position(3, 4);
      of(editor).trigger();
      output.applyEdits([
        const .new(range: Range(3000, 8, 3000, 8), text: '\nfoo\nfoo'),
      ]);
      expect(linesOf(editor), (1, 999, 999));
      showLine(editor, 2995);
      expect(linesOf(editor), (2004, 3002, 999));
      // Somewhere else they stay as they are.
      output.applyEdits([const .new(range: Range(1, 1, 1, 1), text: '\n')]);
      expect(linesOf(editor), (2005, 3003, 999));
      showLine(editor, 1);
      expect(linesOf(editor), (2005, 3003, 999));
    });

    test('a listener that takes the marks away leaves none', () {
      final editor = create(many('foo'))..position = const Position(3, 4);
      of(editor).trigger();
      var isFirst = true;
      editor.text.onDidChangeDecorations.listen((_) {
        if (!isFirst) return;
        isFirst = false;
        editor.updateOptions(EditorOptions(occurrencesHighlight: .off));
      });
      showLine(editor, 2001);
      expect(marks(editor), isEmpty);
      expect(of(editor).hasMarks, isFalse);
      showLine(editor, 1);
      expect(marks(editor), isEmpty);
    });
  });

  group('The commands', () {
    /// An editor with marks at [ranges], and the cursor in the first one.
    CodeEditor withMarks(
      String text,
      List<Range> ranges, {
      void Function(String message)? announce,
    }) {
      final services = createServices(announce: announce);
      provide(services, (_) => [for (final it in ranges) .new(it)]);
      final editor = create(text, services: services);
      of(editor).trigger();
      return editor;
    }

    /// Where [command] brings the cursor from [from].
    Position go(
      CodeEditor editor,
      EditorCommand<void> command, [
      Position? from,
    ]) {
      if (from != null) editor.position = from;
      command.executeJson(editor);
      expect(editor.selection.isEmpty, isTrue);
      return editor.position;
    }

    const next = WordHighlightCommands.next;
    const previous = WordHighlightCommands.previous;
    const trigger = WordHighlightCommands.trigger;

    test('go from mark to mark, around the text, and say where', () {
      withTimers((timers) {
        final said = <String>[];
        final editor = create(
          text,
          services: createServices(announce: said.add),
        );
        timers.elapse(50);
        for (final (command, position) in const [
          (next, Position(1, 9)),
          (next, Position(2, 5)),
          (next, Position(1, 1)),
          (previous, Position(2, 5)),
          (previous, Position(1, 9)),
        ]) {
          expect(go(editor, command), position);
        }
        expect(said, [
          "foo bar foo, 2 of 3 for 'foo'",
          "bar foo foob Foo, 3 of 3 for 'foo'",
          "foo bar foo, 1 of 3 for 'foo'",
          "bar foo foob Foo, 3 of 3 for 'foo'",
          "foo bar foo, 2 of 3 for 'foo'",
        ]);
        expect(timers.activeCount, 0);
      });
    });

    test('go to the nearest one from beside the marks', () {
      final editor = withMarks('a foo b foo c foo d', const [
        Range(1, 15, 1, 18),
        Range(1, 3, 1, 6),
        Range(1, 9, 1, 12),
      ]);
      const inMiddle = Position(1, 7);
      expect(go(editor, next, inMiddle), const Position(1, 9));
      expect(go(editor, previous, inMiddle), const Position(1, 3));
      const atEnd = Position(1, 19);
      expect(go(editor, next, atEnd), const Position(1, 3));
      expect(go(editor, previous, atEnd), const Position(1, 15));
      // From inside of one not to its own start, unless it is the only one
      expect(go(editor, previous, const Position(1, 11)), const Position(1, 3));
      final single = withMarks('foo', const [Range(1, 1, 1, 4)]);
      expect(go(single, next, const Position(1, 2)), const Position(1, 1));
      expect(go(single, previous, const Position(1, 2)), const Position(1, 1));
    });

    test('come past marks that touch or overlap', () {
      final editor = withMarks('foofoo foo', const [
        Range(1, 1, 1, 4),
        Range(1, 4, 1, 7),
        Range(1, 4, 1, 5),
        Range(1, 8, 1, 11),
      ]);
      expect(
        [for (var i = 0; i < 4; i++) go(editor, next).column],
        [4, 8, 1, 4],
      );
      expect(
        [for (var i = 0; i < 4; i++) go(editor, previous).column],
        [1, 8, 4, 1],
      );
    });

    test('keep marks that are at no word, and say nothing there', () {
      withTimers((timers) {
        final said = <String>[];
        final editor = withMarks('if => foo', const [
          Range(1, 1, 1, 3),
          Range(1, 4, 1, 6),
        ], announce: said.add);
        expect(go(editor, next), const Position(1, 4));
        timers.elapse(100);
        expect(marks(editor), [(1, 1), (1, 4)]);
        expect(said, isEmpty);
      });
    });

    test('bring the mark into view', () {
      final editor = create('foo${'\n' * 100}foo', linesInView: 10);
      of(editor).trigger();
      final revealed = RevealedRanges(editor);
      go(editor, next);
      expect(revealed.ranges, hasLength(1));
      expect(revealed.ranges.single.$1, const Range(101, 1, 101, 4));
      expect(
        revealed.ranges.single.$2,
        VerticalRevealType.centerIfOutsideViewport,
      );
    });

    test('end when a listener closes the text', () {
      final editor = create(text);
      of(editor).trigger();
      editor.onDidChangeCursor.listen((_) => editor.setText(null));
      next.executeJson(editor);
      expect(editor.hasOpenText, isFalse);
    });

    test('say nothing when a listener shows another text', () {
      final said = <String>[];
      final services = createServices(announce: said.add);
      final editor = create(text, services: services);
      of(editor).trigger();
      final other = services.createText('x');
      editor.onDidChangeCursor.listen((_) {
        if (editor.text != other) editor.setText(other);
      });
      next.executeJson(editor);
      expect(editor.text, other);
      expect(said, isEmpty);
    });

    test('have their keys only while there are marks', () {
      final editor = create(text);
      EditorCommand<Object?>? commandOf(KeyPress key) =>
          findKeyBinding(editor.services.keyBindings, key, editor)?.command;
      const f7 = KeyPress(.f7);
      const shiftF7 = KeyPress(.f7, shift: true);
      expect(commandOf(f7), isNull);
      expect(commandOf(shiftF7), isNull);
      expect(trigger.canRun(editor), isTrue);
      trigger.executeJson(editor);
      expect(commandOf(f7), next);
      expect(commandOf(shiftF7), previous);
      expect(
        [for (final command in WordHighlightCommands.all) command.id],
        [
          for (final name in ['next', 'prev', 'trigger'])
            'editor.action.wordHighlight.$name',
        ],
      );
    });

    test('are off in an application without the marks', () {
      final services = createTestServices(
        contributions: [BracketFrames.contribution],
      );
      final editor = create(text, services: services);
      for (final command in WordHighlightCommands.all) {
        expect(command.canRun(editor), isFalse);
        editor.services.commands.execute(command.id, editor);
      }
      final LanguageFeatures(:documentHighlight, :multiDocumentHighlight) =
          services.languageFeatures;
      expect(documentHighlight.has(editor.text), isFalse);
      expect(multiDocumentHighlight.has(editor.text), isFalse);
    });
  });

  test('The services take back what finds the words', () {
    final features = LanguageFeatures();
    createTestServices(languageFeatures: features).dispose();
    expect(features.documentHighlight.allNoModel(), isEmpty);
    expect(features.multiDocumentHighlight.allNoModel(), isEmpty);
  });
}

class const _MultiHighlights(
  @override final LanguageSelector selector,
  final void Function(List<ITextModel> others) _onCall, [
  final FutureOr<Map<ResourceUri, List<DocumentHighlight>>?> Function()
      _answer =
      _nothing,
]) implements IMultiDocumentHighlightProvider {
  static Null _nothing() => null;

  @override
  FutureOr<Map<ResourceUri, List<DocumentHighlight>>?>
  provideMultiDocumentHighlights(
    ITextModel primaryModel,
    Position position,
    List<ITextModel> otherModels,
    CancellationToken token,
  ) {
    _onCall(otherModels);
    return _answer();
  }
}
