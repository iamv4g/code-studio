import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/word_highlighter/browser/textual_highlight_provider.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';
import '../../../../test/common/test_text_model.dart';
import 'highlight_providers.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  const first = DocumentHighlight(Range(1, 1, 1, 5));
  const second = DocumentHighlight(Range(1, 6, 1, 10), kind: .write);
  const any = LanguageFilter(language: '*');
  const plaintext = LanguageFilter(language: 'plaintext');

  group('DocumentHighlightProviders', () {
    const position = Position(1, 2);
    late LanguageFeatureRegistry<IDocumentHighlightProvider> registry;
    late ITextModel model;

    setUp(() {
      registry = LanguageFeatureRegistry();
      model = createTextModel('word word word\nword');
    });
    tearDown(() => model.dispose());

    FutureOr<List<DocumentHighlight>?> ask({required bool mergeProviders}) =>
        getOccurrencesAtPosition(
          registry,
          model,
          position,
          .none,
          mergeProviders: mergeProviders,
        );

    void answer(
      LanguageSelector selector,
      FutureOr<List<DocumentHighlight>?> Function() highlights, [
      void Function()? onCall,
    ]) => registry.register(
      selector,
      TestHighlights((_, _, _) {
        onCall?.call();
        return highlights();
      }),
    );

    test('keeps the first answer when merging is disabled', () async {
      final calls = <String>[];
      answer(any, () => const [second], () => calls.add('lower'));
      answer(plaintext, () => const [first], () => calls.add('higher'));
      expect(await ask(mergeProviders: false), [first]);
      expect(calls, ['higher']);
    });

    test('an empty answer still stops the default provider search', () async {
      final calls = <String>[];
      answer(any, () => const [second], () => calls.add('lower'));
      answer(plaintext, () => const [], () => calls.add('higher'));
      expect(await ask(mergeProviders: false), isEmpty);
      expect(calls, ['higher']);
    });

    test('queries different priorities concurrently and deduplicates ranges in provider order', () async {
      final calls = <String>[];
      final higher = Completer<List<DocumentHighlight>>();
      final lower = Completer<List<DocumentHighlight>>();
      const text = DocumentHighlight(Range(1, 11, 1, 15), kind: .text);
      const unspecified = DocumentHighlight(Range(2, 1, 2, 5));
      const overlapping = DocumentHighlight(Range(1, 2, 1, 5), kind: .write);
      answer(any, () => lower.future, () => calls.add('lower'));
      answer(plaintext, () => higher.future, () => calls.add('higher'));

      final pending = ask(mergeProviders: true);
      expect(calls, ['higher', 'lower']);
      lower.complete([
        DocumentHighlight(first.range, kind: .write),
        second,
        DocumentHighlight(text.range),
        DocumentHighlight(unspecified.range, kind: .write),
        overlapping,
      ]);
      await pumpEventQueue();
      higher.complete(const [first, first, text, unspecified]);
      final result = (await pending)!;
      expect(result, hasLength(5));
      for (final (i, expected) in const [
        ...[first, text, unspecified, second, overlapping],
      ].indexed) {
        expect(result[i], same(expected));
      }
    });

    for (final (name, value) in const <(String, List<DocumentHighlight>?)>[
      ('undefined', null),
      ('null', null),
      ('an empty array', []),
    ]) {
      // A provider of Dart has only null for the first two: the second one comes later.
      FutureOr<List<DocumentHighlight>?> highlights() =>
          name == 'null' ? Future.value(value) : value;

      test(
        'merges other providers when a higher-priority provider returns $name',
        () async {
          answer(any, () => const [second]);
          answer(plaintext, highlights);
          expect(await ask(mergeProviders: true), [second]);
        },
      );

      test(
        'does not use textual fallback when a matching provider returns $name',
        () async {
          registry.register(any, const TextualHighlightProvider());
          answer(plaintext, highlights);
          expect(await ask(mergeProviders: true), value);
        },
      );
    }

    test(
      'reports provider failures without discarding successful results',
      () async {
        final errors = <Object>[];
        final before = errorHandler.unexpectedErrorHandler;
        errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
        addTearDown(() => errorHandler.unexpectedErrorHandler = before);
        final synchronousError = StateError('synchronous failure');
        final asynchronousError = StateError('asynchronous failure');
        answer(plaintext, () => const [first]);
        answer(plaintext, () => throw const CancellationError());
        answer(plaintext, () => Future.error(asynchronousError));
        answer(plaintext, () => throw synchronousError);

        expect(await ask(mergeProviders: true), [first]);
        expect(errors, [same(synchronousError), same(asynchronousError)]);
        // And without merging the next one is asked.
        expect(await ask(mergeProviders: false), [first]);
      },
    );

    const words = [
      Range(1, 1, 1, 5),
      Range(1, 6, 1, 10),
      Range(1, 11, 1, 15),
      Range(2, 1, 2, 5),
    ];

    test('uses textual fallback only when no other provider matches', () async {
      answer(
        const LanguageFilter(language: 'javascript'),
        () => const [first],
        () => fail('It is for another language'),
      );
      registry.register(any, const TextualHighlightProvider());
      final result = (await ask(mergeProviders: true))!;
      expect([for (final it in result) it.range], words);
      expect({for (final it in result) it.kind}, {DocumentHighlightKind.text});
    });

    test('keeps wildcard extension providers but excludes the built-in textual provider', () async {
      answer(any, () => const [first]);
      registry.register(any, const TextualHighlightProvider());
      expect(await ask(mergeProviders: true), [first]);
    });

    test('preserves textual fallback after a declined answer when merging is disabled', () async {
      registry.register(any, const TextualHighlightProvider());
      answer(plaintext, () => null);
      final result = (await ask(mergeProviders: false))!;
      expect([for (final it in result) it.range], words);
    });

    test('preserves exclusive document selectors', () async {
      final calls = <String>[];
      answer(any, () => const [second], () => calls.add('wildcard'));
      answer(
        const LanguageFilter(language: 'plaintext', isExclusive: true),
        () => const [first],
        () => calls.add('exclusive'),
      );
      expect(await ask(mergeProviders: true), [first]);
      expect(calls, ['exclusive']);
    });

    test('returns an empty map without providers', () {
      expect(ask(mergeProviders: true), isNull);
      expect(ask(mergeProviders: false), isNull);
    });
  });

  group('WordHighlighterContribution', () {
    late EditorServices services;
    setUp(() => services = createTestServices());

    (CodeEditor, WordHighlighter) create({
      EditorOptions? options,
      ITextModel? model,
    }) {
      final editor = createWholeEditor(
        'word word word',
        services: services,
        options: options,
        model: model,
      )..viewModel.hasFocus = true;
      return (editor, WordHighlighter.of(editor)!);
    }

    List<Range> marksIn(ITextModel text) => [
      for (final ModelDecoration(:options, :range) in text.getAllDecorations())
        if (options.description == 'word-highlight') range,
    ];

    void showMarks(WordHighlighter highlighter) {
      services.languageFeatures.documentHighlight.register(
        any,
        TestHighlights((_, _, _) => const [first]),
      );
      highlighter.trigger();
    }

    // Here the editors keep the ids, and what can be left over are the marks.
    test(
      'releases stored decoration IDs when the last editor detaches its model',
      () {
        final text = services.createText('word word word');
        final (editor, highlighter) = create(model: text);
        showMarks(highlighter);
        expect(marksIn(text), [first.range]);
        editor.setText(null);
        expect(marksIn(text), isEmpty);
        expect(highlighter.hasMarks, isFalse);
      },
    );

    test('releases stored decoration IDs for a replaced model', () {
      final text = services.createText('word word word');
      final (editor, highlighter) = create(model: text);
      showMarks(highlighter);
      final replacement = services.createText('word word word');
      addTearDown(replacement.dispose);
      editor.setText(replacement);
      expect(marksIn(text), isEmpty);
      expect(highlighter.hasMarks, isFalse);
    });

    test('releases stored decoration IDs when the model is disposed', () {
      final text = services.createText('word word word');
      final (editor, highlighter) = create(model: text);
      showMarks(highlighter);
      text.dispose();
      expect(editor.hasOpenText, isFalse);
      expect(highlighter.hasMarks, isFalse);
    });

    test('releases stored decoration IDs when the remaining editor has no highlighter', () {
      final text = services.createText('word word word');
      final (editor, highlighter) = create(model: text);
      // Here every editor has one, but it can be off.
      final (_, off) = create(
        model: text,
        options: EditorOptions(occurrencesHighlight: .off),
      );
      showMarks(highlighter);
      expect(marksIn(text), [first.range]);
      editor.setText(null);
      expect(marksIn(text), isEmpty);
      expect(off.hasMarks, isFalse);
    });

    test(
      'cancels in-flight merged results when the setting is disabled',
      () async {
        final (editor, highlighter) = create(
          options: EditorOptions(occurrencesHighlightFromAllProviders: true),
        );
        final pending = Completer<List<DocumentHighlight>>();
        CancellationToken? token;
        services.languageFeatures.documentHighlight
          ..register(
            any,
            TestHighlights((_, _, it) {
              token = it;
              return pending.future;
            }),
          )
          ..register(plaintext, TestHighlights((_, _, _) => const [first]));

        highlighter.trigger();
        await pumpEventQueue();
        editor.updateOptions(
          EditorOptions(occurrencesHighlightFromAllProviders: false),
        );
        await pumpEventQueue();
        pending.complete(const [second]);
        await pumpEventQueue();
        highlighter.goToMark(isNext: true);

        expect(token!.isCancellationRequested, isTrue);
        expect(editor.position.column, 1);
      },
    );

    test('does not start highlighting when occurrences are disabled', () async {
      final (editor, highlighter) = create(
        options: EditorOptions(occurrencesHighlight: .off),
      );
      services.languageFeatures.documentHighlight.register(
        any,
        TestHighlights((_, _, _) => fail('Nobody needs it')),
      );
      editor.updateOptions(
        EditorOptions(occurrencesHighlightFromAllProviders: true),
      );
      await pumpEventQueue();
      expect(highlighter.hasMarks, isFalse);
    });

    test('discards merged results from a replaced model', () async {
      final (editor, highlighter) = create(
        options: EditorOptions(occurrencesHighlightFromAllProviders: true),
      );
      final text = editor.text;
      final pending = Completer<List<DocumentHighlight>>();
      CancellationToken? token;
      services.languageFeatures.documentHighlight
        ..register(
          any,
          TestHighlights((model, _, it) {
            if (model != text) return const [second];
            token = it;
            return pending.future;
          }),
        )
        ..register(plaintext, TestHighlights((_, _, _) => const [first]));

      highlighter.trigger();
      await pumpEventQueue();
      final replacement = services.createText('word word word');
      addTearDown(replacement.dispose);
      editor.setText(replacement);
      // Upstream searches at once here, and this after the pause.
      expect(token!.isCancellationRequested, isTrue);
      highlighter.trigger();
      pending.complete(const [
        DocumentHighlight(Range(1, 11, 1, 15), kind: .text),
      ]);
      await pumpEventQueue();
      highlighter.goToMark(isNext: true);

      expect(editor.position.column, 6);
      text.dispose();
    });
  });
}
