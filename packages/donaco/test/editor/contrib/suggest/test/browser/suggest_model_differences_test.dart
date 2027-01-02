import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_model.dart';
import 'package:fake_async/fake_async.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';
import '../../../../test/common/comment_tokenizer.dart';
import 'suggest_items.dart';

/// What upstream has no test for, or does in another way.
void main() {
  ensureNoErrorsAreReportedInTestSuite();

  late LanguageFeatures features;
  late List<String> log;
  setUp(() {
    features = LanguageFeatures();
    log = [];
  });

  (CodeEditor, SuggestModel) create(
    String text, {
    EditorOptions? options,
    IEditorClipboard? clipboard,
  }) {
    final editor = createWholeEditor(
      text,
      options: options,
      services: createTestServices(
        languageFeatures: features,
        clipboard: clipboard,
        contributions: const [SnippetController.contribution],
      ),
    );
    editor
      ..viewModel.hasWidgetFocus = true
      ..position = editor.text.fullModelRange.endPosition;
    final model = SuggestModel(editor)
      ..onDidTrigger.listen((_) => log.add('ask'))
      ..onDidCancel.listen((_) => log.add('cancel'))
      ..onDidSuggest.listen(
        (event) => log.add(
          '${event.list.items.take(3).labels.join(' ')}'
          '${event.isFrozen ? ' (frozen)' : ''}',
        ),
      );
    addTearDown(model.dispose);
    return (editor, model);
  }

  IDisposable provide(
    ProviderResult<CompletionList> Function() answer, {
    List<String> characters = const [],
  }) => features.completion.register(
    const LanguageFilter(language: '*'),
    TestProvider((_, _, _, _) => answer(), triggerCharacters: characters),
  );

  CompletionList items(List<String> labels, {String? insertText}) =>
      CompletionList([
        for (final label in labels)
          CompletionItem(
            label: label,
            kind: .method,
            insertText: insertText ?? label,
            insertAsSnippet: insertText != null,
          ),
      ]);

  /// Runs what waits, but no more than the quick suggestions need.
  void settle(FakeAsync time) => time.elapse(const Duration(milliseconds: 20));

  const manual = SuggestTrigger(isAuto: false);

  test('nothing waits if nobody can suggest anything', () {
    fakeAsync((time) {
      final (editor, _) = create('');
      editor.type('a');
      expect(time.pendingTimers, isEmpty);
    });
  });

  test('the list knows whether it waits quietly until it has something', () {
    fakeAsync((time) {
      provide(() => items(['foo']));
      final (editor, model) = create('f');
      for (final (trigger, isShy) in const [
        (SuggestTrigger(isAuto: false), false),
        (SuggestTrigger(isAuto: false, isShy: true), true),
      ]) {
        editor.position = const Position(1, 2);
        model.trigger(trigger);
        settle(time);
        expect(model.activeTrigger?.isShy, isShy);
        editor.type('o');
        settle(time);
        expect(model.activeTrigger?.isShy, isShy);
        editor.runCommand('deleteLeft', source: 'keyboard');
        model.cancel();
      }
    });
  });

  test('a provider that never answers leaves the editor alone', () {
    fakeAsync((time) {
      provide(() => Completer<CompletionList>().future);
      final (editor, model) = create('');
      editor.type('a');
      settle(time);
      editor.type('b');
      expect(editor.text.getValue(), 'ab');
      expect(model.activeTrigger?.isAuto, isTrue);
      expect(time.pendingTimers, isEmpty);
      model.cancel();
      expect(model.activeTrigger, isNull);
      expect(log, ['ask', 'cancel']);
    });
  });

  test('an answer for a request that is over is dropped', () {
    fakeAsync((time) {
      final answers = <Completer<CompletionList>>[];
      provide(() {
        answers.add(Completer());
        return answers.last.future;
      });
      final (_, model) = create('f');
      model
        ..trigger(manual)
        ..trigger(manual);
      answers.last.complete(items(['foo']));
      time.flushMicrotasks();
      answers.first.complete(items(['fob']));
      time.flushMicrotasks();
      expect(log, ['ask', 'cancel', 'ask', 'foo']);
    });
  });

  test('an answer after the editor has another text is disposed of', () {
    fakeAsync((time) {
      final answer = Completer<CompletionList>();
      var disposed = 0;
      provide(() => answer.future);
      final (editor, model) = create('f');
      model.trigger(manual);
      editor.setText(null);
      expect(log, ['ask', 'cancel']);
      answer.complete(_List(() => disposed++));
      time.flushMicrotasks();
      expect(log, hasLength(2));
      expect(disposed, 1);
    });
  });

  test('what was typed while the providers worked counts', () {
    fakeAsync((time) {
      final answer = Completer<CompletionList>();
      provide(() => answer.future);
      final (editor, _) = create('');
      editor.type('f');
      settle(time);
      editor.type('oo');
      answer.complete(items(['fob', 'foo', 'football']));
      time.flushMicrotasks();
      expect(log, ['ask', 'foo football']);
    });
  });

  group('clipboard', () {
    test('is read only for a snippet that has it', () {
      fakeAsync((time) {
        var reads = 0;
        final clipboard = _Clipboard(() {
          reads++;
          return Future.value(const ClipboardContent(text: 'bar'));
        });
        provide(() => items(['foo']));
        final (_, model) = create('f', clipboard: clipboard);
        model.trigger(manual);
        settle(time);
        expect(reads, 0);

        provide(() => items(['fob'], insertText: r'$CLIPBOARD'));
        // The list that is there asks again by itself.
        settle(time);
        expect(reads, 1);
      });
    });

    test('a list that waits for it does not replace a newer one', () {
      fakeAsync((time) {
        final reads = <Completer<ClipboardContent>>[];
        provide(() => items(['foo'], insertText: r'$CLIPBOARD'));
        final (_, model) = create(
          'f',
          clipboard: _Clipboard(() {
            reads.add(Completer());
            return reads.last.future;
          }),
        );
        model.trigger(manual);
        time.flushMicrotasks();
        model.trigger(manual);
        time.flushMicrotasks();
        reads.last.complete(const ClipboardContent(text: 'bar'));
        time.flushMicrotasks();
        reads.first.complete(const ClipboardContent(text: 'bar'));
        time.flushMicrotasks();
        expect(log, ['ask', 'cancel', 'ask', 'foo']);
      });
    });

    for (final (name, read) in [
      ('never answers', () => Completer<ClipboardContent>().future),
      (
        'may not be read',
        () => Future<ClipboardContent>.error(StateError('denied')),
      ),
    ]) {
      test('one that $name keeps nothing away', () {
        fakeAsync((time) {
          final previous = errorHandler.unexpectedErrorHandler;
          errorHandler.unexpectedErrorHandler = (_, _) {};
          provide(() => items(['foo'], insertText: r'$CLIPBOARD'));
          final (_, model) = create('f', clipboard: _Clipboard(read));
          model.trigger(manual);
          time.elapse(const Duration(milliseconds: 500));
          errorHandler.unexpectedErrorHandler = previous;
          expect(log, ['ask', 'foo']);
          expect(time.pendingTimers, isEmpty);
        });
      });
    }
  });

  group('a long list', () {
    final labels = [for (var i = 0; i < 300000; i++) 'foo${i}bar'];

    test('comes in slices, and only the last letter counts', () async {
      provide(() => items(labels));
      final (editor, model) = create('f');
      final shown = StreamIterator(_suggestionsOf(model));
      model.trigger(manual);
      expect(await shown.moveNext(), isTrue);
      log.clear();

      editor.type('o');
      expect(log, isEmpty, reason: 'it did not wait for 300,000 items');
      editor.type('9');
      expect(await shown.moveNext(), isTrue);
      expect(log, ['foo90000bar foo90001bar foo90002bar']);
    });

    test('is finished at once for who needs it', () async {
      provide(() => items(labels));
      final (editor, model) = create('f');
      final shown = StreamIterator(_suggestionsOf(model));
      model.trigger(manual);
      await shown.moveNext();
      log.clear();

      editor.type('9');
      expect(log, isEmpty);
      model.finishFilter();
      expect(log, hasLength(1));
      model.finishFilter();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(log, hasLength(1), reason: 'nothing goes on behind it');
    });

    test('closes if the next letter is a number behind a space', () async {
      for (final trigger in const [SuggestTrigger(isAuto: true), manual]) {
        final registration = provide(() => items(labels));
        final (editor, model) = create('f');
        final shown = StreamIterator(_suggestionsOf(model));
        model.trigger(trigger);
        await shown.moveNext();
        log.clear();

        editor
          ..type(' ')
          ..type('1');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(log, ['cancel']);
        expect(model.activeTrigger, isNull);
        registration.dispose();
      }
    });

    test('that came and was not shown yet stays if nothing fits', () async {
      provide(() => items(labels));
      final (editor, model) = create('f');
      model.trigger(manual);
      while (!model.isUpToDate) {
        await Future<void>.delayed(Duration.zero);
      }
      log.clear();
      editor.type('x');
      model.finishFilter();
      editor.type('y');
      model.finishFilter();
      expect(log, [
        for (var i = 0; i < 2; i++)
          'foo0bar foo100000bar foo100001bar (frozen)',
      ]);
    });

    test('ends with the request', () async {
      provide(() => items(labels));
      final (editor, model) = create('f');
      final shown = StreamIterator(_suggestionsOf(model));
      model.trigger(manual);
      await shown.moveNext();
      log.clear();

      editor.type('9');
      model.cancel();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(log, ['cancel']);
    });
  });

  test('a letter that is composed brings the list only at its end', () {
    fakeAsync((time) {
      provide(() => items(['ôn']));
      final (editor, _) = create('');
      void compose(String text, int before) => editor.compositionType(
        text,
        replacePrevCharCount: before,
        replaceNextCharCount: 0,
        positionDelta: 0,
      );
      editor.startComposition();
      compose('o', 0);
      settle(time);
      compose('ô', 1);
      settle(time);
      expect(log, isEmpty);
      editor.endComposition();
      settle(time);
      expect(log, ['ask', 'ôn']);

      // The list stays as it is while the next one is composed.
      editor.startComposition();
      compose('m', 0);
      settle(time);
      expect(log, ['ask', 'ôn']);
      compose('n', 1);
      editor.endComposition();
      expect(log, ['ask', 'ôn', 'ôn']);
    });
  });

  test('the end of a composition is one change, also if it closes a pair', () {
    fakeAsync((time) {
      provide(() => items(['foo"', 'foo']));
      final (editor, model) = create('');
      final registration = editor.services.languageConfigurations.register(
        editor.text.languageId,
        const LanguageConfiguration(
          autoClosingPairs: [AutoClosingPairConditional(open: '"', close: '"')],
        ),
      );
      addTearDown(registration.dispose);
      model.trigger(manual);
      settle(time);
      log.clear();
      editor
        ..startComposition()
        ..compositionType(
          '"',
          replacePrevCharCount: 0,
          replaceNextCharCount: 0,
          positionDelta: 0,
        )
        ..endComposition();
      settle(time);
      expect(editor.text.getValue(), '""');
      expect(log, hasLength(1));
    });
  });

  test('no timer waits for the clipboard after the end', () {
    fakeAsync((time) {
      provide(() => items(['foo'], insertText: r'$CLIPBOARD'));
      final (_, model) = create(
        'f',
        clipboard: _Clipboard(() => Completer<ClipboardContent>().future),
      );
      model.trigger(manual);
      time.flushMicrotasks();
      expect(time.pendingTimers, isNotEmpty);
      model.dispose();
      time.flushMicrotasks();
      expect(time.pendingTimers, isEmpty);
    });
  });

  test('a listener can end the list while it comes', () {
    fakeAsync((time) {
      provide(() => items(['foo']));
      final (editor, model) = create('f');
      final listener = model.onDidTrigger.listen((_) => model.cancel());
      model.trigger(manual);
      settle(time);
      expect(model.activeTrigger, isNull);
      expect(log, ['ask', 'cancel']);

      // Or ask again when one ends.
      listener.dispose();
      log.clear();
      model.trigger(manual);
      settle(time);
      late final IDisposable again;
      again = model.onDidCancel.listen((_) {
        again.dispose();
        model.trigger(const SuggestTrigger(isAuto: true));
      });
      model.trigger(manual);
      settle(time);
      expect(model.activeTrigger?.isAuto, isFalse);
      expect(log.last, 'foo');
      expect(log.where((it) => it == 'foo'), hasLength(2));
      expect(editor.text.getValue(), 'f');
    });
  });

  test('only an editor with the focus suggests by itself', () {
    fakeAsync((time) {
      provide(() => items(['foo']));
      final (editor, _) = create('');
      editor.type('f');
      editor.viewModel.hasWidgetFocus = false;
      settle(time);
      expect(log, isEmpty);
    });
  });

  test('a snippet can keep the list away that nobody asked for', () {
    for (final (prevents, expected) in [
      (true, <String>[]),
      (false, ['ask', 'foo']),
    ]) {
      fakeAsync((time) {
        features = LanguageFeatures();
        log = [];
        provide(() => items(['foo']));
        final (editor, _) = create(
          '',
          options: EditorOptions(
            suggest: EditorSuggestOptions(
              snippetsPreventQuickSuggestions: prevents,
            ),
          ),
        );
        editor
            .getContribution(SnippetController.contribution)!
            .insert(r'($1, $2)');
        editor.type('f');
        settle(time);
        expect(log, expected);
      });
    }
  });

  test('characters ask as long as the options let them', () {
    fakeAsync((time) {
      provide(() => items(['foo']), characters: ['.', '😀']);
      final (editor, model) = create('');
      // So that the character is no word, which would bring the list anyway.
      editor.services.languageConfigurations.register(
        kPlaintextLanguageId,
        LanguageConfiguration(wordPattern: RegExp(r'\w+')),
      );
      for (final character in ['.', '😀']) {
        editor.type(character);
        settle(time);
        expect(model.activeTrigger?.character, character);
        expect(log.last, 'foo');
      }

      editor.updateOptions(EditorOptions(suggestOnTriggerCharacters: false));
      model.cancel();
      log.clear();
      editor.type('.');
      settle(time);
      editor.updateOptions(EditorOptions(suggestOnTriggerCharacters: true));
      editor.type('.');
      settle(time);
      expect(log, ['ask', 'foo']);
    });
  });

  test('a character of two halves asks, and a half of one does not', () {
    fakeAsync((time) {
      provide(() => items(['foo']), characters: ['😀']);
      final (editor, _) = create('');
      editor.services.languageConfigurations.register(
        kPlaintextLanguageId,
        LanguageConfiguration(wordPattern: RegExp(r'\w+')),
      );
      editor.type('\u{de00}');
      settle(time);
      expect(log, isEmpty);
      editor.type('a😀');
      settle(time);
      expect(log, ['ask', 'foo']);
    });
  });

  test('without a text nobody is asked', () {
    fakeAsync((time) {
      provide(() => items(['foo']), characters: ['.']);
      final (editor, model) = create('.');
      editor.startComposition();
      editor.setText(null);
      log.clear();
      provide(() => items(['bar']), characters: ['.']);
      model.trigger(manual);
      settle(time);
      expect(log, isEmpty);
    });
  });

  test('the letter before the cursor says whether it is in a comment', () {
    final registration = tokenizationRegistry.register(
      kPlaintextLanguageId,
      CommentTokenizer(),
    );
    addTearDown(registration.dispose);
    for (final (before, asks) in [
      ('a', true),
      ('/*a', false),
      ('/**/a', true),
      ('a/* *', false),
      ('/**/', true),
      ('/*|*/ a', false),
    ]) {
      fakeAsync((time) {
        features = LanguageFeatures();
        log = [];
        provide(() => items(['ab']));
        final (editor, _) = create(
          before.replaceFirst('|', ''),
          options: EditorOptions(
            quickSuggestions: const EditorQuickSuggestionsOptions(
              other: .on,
              comments: .off,
              strings: .off,
            ),
          ),
        );
        if (before.indexOf('|') case final at when at >= 0) {
          editor.position = Position(1, at + 1);
        }
        editor.type('b');
        settle(time);
        expect(log.firstOrNull, asks ? 'ask' : null, reason: before);
      });
    }
  });

  test('a selection closes the list, also with a key', () {
    fakeAsync((time) {
      provide(() => items(['foo']));
      final (editor, model) = create('fo');
      model.trigger(manual);
      settle(time);
      editor.runCommand('cursorLeftSelect', source: 'keyboard');
      expect(log, ['ask', 'foo', 'cancel']);
    });
  });

  group('with Backspace after nothing fitted anymore', () {
    final options = EditorOptions(
      quickSuggestions: const EditorQuickSuggestionsOptions(
        other: .off,
        comments: .off,
        strings: .off,
      ),
      suggest: const EditorSuggestOptions(reopenOnDelete: true),
    );

    test('the list comes back, also at the beginning of a line', () {
      for (final before in ['', 'a ', '  ']) {
        fakeAsync((time) {
          features = LanguageFeatures();
          log = [];
          provide(() => items(['foo']));
          final (editor, model) = create('${before}f', options: options);
          model.trigger(const SuggestTrigger(isAuto: true));
          settle(time);
          editor.type('x');
          settle(time);
          expect(log, ['ask', 'foo', 'cancel']);
          editor.runCommand('deleteLeft', source: 'keyboard');
          settle(time);
          expect(log, [
            'ask',
            'foo',
            'cancel',
            'ask',
            'foo',
          ], reason: '"$before"');
        });
      }
    });

    test('it does not come back in another line', () {
      fakeAsync((time) {
        provide(() => items(['foo']));
        final (editor, model) = create('f', options: options);
        model.trigger(const SuggestTrigger(isAuto: true));
        settle(time);
        editor
          ..type('x')
          ..type('\n')
          ..type('fy')
          ..runCommand('deleteLeft', source: 'keyboard');
        settle(time);
        expect(log, ['ask', 'foo', 'cancel']);
      });
    });

    test('it does not come back when all is deleted', () {
      fakeAsync((time) {
        provide(() => items(['foo']), characters: [' ']);
        final (editor, model) = create('a ', options: options);
        model.trigger(const SuggestTrigger(isAuto: true));
        settle(time);
        editor
          ..type('x')
          ..runCommand('deleteLeft', source: 'keyboard');
        settle(time);
        expect(log, ['ask', 'foo', 'cancel']);
      });
    });

    test('all who were asked before are asked, also after a character', () {
      fakeAsync((time) {
        provide(() => items(['foo.bar']));
        provide(() => items(['bar']), characters: ['.']);
        final (editor, model) = create('', options: options);
        editor.services.languageConfigurations.register(
          kPlaintextLanguageId,
          LanguageConfiguration(wordPattern: RegExp(r'[\w.]+')),
        );
        model.trigger(const SuggestTrigger(isAuto: true));
        settle(time);
        expect(log, ['ask', 'bar foo.bar']);
        log.clear();
        for (final key in ['f', '.', 'b', 'x']) {
          editor.type(key);
          settle(time);
        }
        expect(log.last, 'cancel');
        log.clear();
        editor.runCommand('deleteLeft', source: 'keyboard');
        settle(time);
        expect(log, ['ask', 'foo.bar']);
      });
    });
  });

  test('another word asks again, and that is no end of the list', () {
    fakeAsync((time) {
      provide(() => items(['foo']));
      final (editor, model) = create('');
      final cancelled = <bool>[];
      model.onDidCancel.listen((event) => cancelled.add(event.isRetrigger));
      model.trigger(manual);
      settle(time);
      editor.type('a b');
      settle(time);
      expect(cancelled, [true]);
    });
  });

  test('the list goes when its last provider goes', () {
    fakeAsync((time) {
      final registration = features.completion.register(
        const LanguageFilter(language: '*'),
        TestProvider.of([
          const CompletionItem(label: 'foo', kind: .method, insertText: 'foo'),
        ]),
      );
      final (_, model) = create('f');
      model.trigger(manual);
      settle(time);
      registration.dispose();
      expect(log, ['ask', 'foo', 'cancel']);
    });
  });

  test('a disposed model is silent, and disposes of what it has', () {
    fakeAsync((time) {
      var disposed = 0;
      provide(
        () => _List(() => disposed++, [
          const CompletionItem(label: 'foo', kind: .method, insertText: 'foo'),
        ]),
      );
      final (editor, model) = create('f');
      model.trigger(manual);
      settle(time);
      model.dispose();
      expect(disposed, 1);
      editor.type('o');
      settle(time);
      expect(log, ['ask', 'foo']);
      expect(time.pendingTimers, isEmpty);
    });
  });
}

Stream<SuggestedEvent> _suggestionsOf(SuggestModel model) {
  final controller = StreamController<SuggestedEvent>();
  addTearDown(() => unawaited(controller.close()));
  model.onDidSuggest.listen(controller.add);
  return controller.stream;
}

class _List(final void Function() _onDispose, [super.suggestions = const []])
    extends CompletionList {
  @override
  void dispose() => _onDispose();
}

class _Clipboard(final Future<ClipboardContent> Function() _read)
    implements IEditorClipboard {
  @override
  Future<ClipboardContent> read() => _read();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
