import 'dart:async';
import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/supports/tokenization.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/model/text_model_tokens.dart';
import 'package:donaco/src/editor/common/model/tokens/annotations.dart';
import 'package:donaco/src/editor/common/model/tokens/tokenizer_syntax_token_backend.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_multiline_tokens.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_multiline_tokens_builder.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:donaco/src/editor/common/tokens/sparse_multiline_tokens.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/timers.dart';
import '../../../../base/test/common/utils.dart';
import '../comment_tokenizer.dart';
import '../modes/test_language_configuration_service.dart';
import '../test_text_model.dart';

// These are our own tests of the units in upstream's folder model/tokens, which
// has a test only for annotations.ts.
void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  late CommentTokenizer support;
  late List<String> log;

  /// The work that waits for idle time.
  late List<void Function(Duration)> idle;

  /// Does all the work, in as many steps as it takes.
  void runIdle() {
    while (idle.isNotEmpty) {
      idle.removeAt(0)(.zero);
    }
  }

  setUp(() {
    log = [];
    idle = [];
    final previous = runWhenGlobalIdle;
    addTearDown(() => runWhenGlobalIdle = previous);
    runWhenGlobalIdle = (callback) {
      idle.add(callback);
      return _Cancel(() => idle.remove(callback));
    };
    support = CommentTokenizer();
    addTearDown(tokenizationRegistry.register('test', support).dispose);
  });

  void hear<T>(Event<T> event, void Function(T) listener) =>
      addTearDown(event.listen(listener).dispose);

  /// A model that writes the events of its tokens and its language into [log].
  TextModel create(
    String text, {
    String languageId = 'test',
    TestLanguageConfigurationService? languageConfigurationService,
  }) {
    final model = createTextModel(
      text,
      languageId: languageId,
      languageConfigurationService: languageConfigurationService,
    );
    addTearDown(model.dispose);
    hear(model.onDidChangeTokens, (event) {
      final kind = event.semanticTokensApplied ? 'semantic' : 'tokens';
      final ranges = [
        for (final (:fromLineNumber, :toLineNumber) in event.ranges)
          '$fromLineNumber-$toLineNumber',
      ];
      log.add('$kind ${ranges.join(' ')}');
    });
    hear(
      model.onDidChangeLanguage,
      (event) => log.add('language ${event.newLanguage}'),
    );
    hear(
      model.onDidChangeLanguageConfiguration,
      (_) => log.add('configuration'),
    );
    return model;
  }

  List<String> takeLog() {
    final result = [...log];
    log.clear();
    return result;
  }

  group('The tokens of the syntax', () {
    test('come from the tokenizer when a line needs them', () {
      final model = create('a\n/* b\nc */ d');
      final tokens = model.tokenization;
      expect(tokens.hasTokens, isFalse);
      expect(tokens.hasAccurateTokensForLine(3), isFalse);
      expect(tokens.isCheapToTokenize(1), isTrue);
      expect(tokens.isCheapToTokenize(3), isFalse);
      expect(_show(tokens.getLineTokens(3)), '0:other');

      tokens.forceTokenization(3);
      expect(takeLog(), ['tokens 1-3']);
      expect(tokens.hasTokens, isTrue);
      expect(tokens.hasAccurateTokensForLine(3), isTrue);
      expect(_show(tokens.getLineTokens(3)), '0:comment 4:other');

      tokens.forceTokenization(3);
      expect(takeLog(), isEmpty);
    });

    test('come only for what is cheap, if asked so', () {
      final model = create('a\nb\n${'c' * 2048}');
      final tokens = model.tokenization;
      model.tokenization.tokenizeIfCheap(3);
      expect(tokens.isCheapToTokenize(3), isFalse);
      expect(support.takeLines(), isEmpty);
      tokens.tokenizeIfCheap(1);
      expect(support.takeLines(), ['a']);
    });

    test('follow the text', () {
      final model = create('a\n/* b */\nc');
      final tokens = model.tokenization..forceTokenization(3);
      support.takeLines();
      model.applyEdits(const [
        SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x\ny'),
      ]);
      expect(_show(tokens.getLineTokens(3)), '0:comment');
      expect(tokens.hasAccurateTokensForLine(4), isFalse);
      tokens.forceTokenization(4);
      expect(support.takeLines(), ['x', 'ya']);

      // The end of a line has no say in its tokens.
      model.setEol(.crlf);
      expect(tokens.hasAccurateTokensForLine(4), isTrue);
    });

    test('end where the first line of an inserted text ends', () {
      final model = create('a/*b*/c');
      final tokens = model.tokenization..forceTokenization(1);
      model.applyEdits(const [
        SingleEditOperation(range: Range(1, 2, 1, 2), text: 'xyz\nw'),
      ]);
      final line = tokens.getLineTokens(1);
      expect([for (var i = 0; i < line.count; i++) line.getEndOffset(i)], [4]);
    });

    test('begin again with a new text, without an event', () {
      final model = create('/* a */');
      model.tokenization.forceTokenization(1);
      takeLog();
      model.setValue('b');
      expect(takeLog(), isEmpty);
      expect(model.tokenization.hasTokens, isFalse);
      expect(model.tokenization.hasAccurateTokensForLine(1), isFalse);
    });

    test('begin again when the registry says so', () {
      final model = create('a\nb');
      model.tokenization.forceTokenization(2);
      takeLog();
      tokenizationRegistry.handleChange(['other']);
      expect(takeLog(), isEmpty);
      tokenizationRegistry.handleChange(['other', 'test']);
      expect(takeLog(), ['tokens 1-2']);
      expect(model.tokenization.hasTokens, isFalse);
    });

    test('are not there for a tokenizer that cannot start', () {
      final errors = <Object>[];
      final previous = errorHandler.unexpectedErrorHandler;
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
      errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
      addTearDown(
        tokenizationRegistry.register('broken', _BrokenTokenizer()).dispose,
      );
      final model = create('a', languageId: 'broken');
      expect(errors.single, isA<StateError>());
      model.tokenization.forceTokenization(1);
      expect(model.tokenization.hasTokens, isFalse);
      expect(model.tokenization.hasAccurateTokensForLine(1), isTrue);
    });

    test('are not there for a very large text', () {
      final model = create('/* ${'a' * (20 * 1024 * 1024)}');
      expect(model.isTooLargeForTokenization, isTrue);
      model.tokenization.forceTokenization(1);
      expect(support.lines, isEmpty);
    });

    test('can be asked for text that is not there', () {
      final tokens = create('/* a\nb').tokenization;
      StandardTokenType typeOf(int line, int column) =>
          tokens.getTokenTypeIfInsertingCharacter(line, column, 'x');
      expect(typeOf(2, 1), StandardTokenType.comment);
      expect(typeOf(1, 1), StandardTokenType.other);
      // A position behind the text is that of its end.
      expect(typeOf(7, 9), StandardTokenType.comment);
      expect(tokens.tokenizeLinesAt(2, ['*/ c', '/*'])!.map(_show), [
        '0:comment 2:other',
        '0:comment',
      ]);
    });

    test('can be asked while a listener changes the text', () {
      for (final (text, expected) in const [
        ('', StandardTokenType.other),
        ('/*', StandardTokenType.other),
        ('/*\n', StandardTokenType.comment),
      ]) {
        final model = create('abc\nde');
        final subscription = model.onDidChangeTokens.listen((_) {
          if (model.getValue() == 'abc\nde') {
            model
              ..setValue(text)
              ..tokenization.forceTokenization(model.lineCount);
          }
        });
        expect(
          model.tokenization.getTokenTypeIfInsertingCharacter(2, 3, 'x'),
          expected,
          reason: text,
        );
        subscription.dispose();
      }
    });

    test('can be asked while a listener disposes of the model', () {
      for (final line in [1, 2]) {
        final model = create('/* a\nb');
        final subscription = model.onDidChangeTokens.listen(
          (_) => model.dispose(),
        );
        expect(
          model.tokenization.getTokenTypeIfInsertingCharacter(line, 2, 'x'),
          StandardTokenType.other,
        );
        expect(model.isDisposed, isTrue);
        subscription.dispose();
      }
      final model = create('/* a\nb');
      final subscription = model.onDidChangeTokens.listen(
        (_) => model.dispose(),
      );
      expect(model.tokenization.tokenizeLinesAt(2, ['c'])!.map(_show), [
        '0:comment',
      ]);
      expect(model.isDisposed, isTrue);
      subscription.dispose();
    });

    test('go with the model, also when somebody keeps it', () {
      final model = create('a\nb')..tokenization.forceTokenization(2);
      expect(model.tokenization.hasTokens, isTrue);
      model.dispose();
      expect(model.tokenization.hasTokens, isFalse);
    });

    test('refuse a line that is not there', () {
      final tokens = create('a').tokenization;
      for (final ask in <void Function(int)>[
        tokens.forceTokenization,
        tokens.tokenizeIfCheap,
        tokens.isCheapToTokenize,
        tokens.hasAccurateTokensForLine,
        tokens.getLineTokens,
      ]) {
        ask(1);
        for (final line in [0, 2]) {
          expect(() => ask(line), throwsA(isA<BugIndicatingError>()));
        }
      }
    });
  });

  group('A new language', () {
    test('has its own tokens before anybody hears of it', () {
      final model = create('/* a */');
      final tokens = model.tokenization..forceTokenization(1);
      takeLog();
      model.setLanguage('plaintext');
      expect(takeLog(), ['tokens 1-1', 'language plaintext', 'configuration']);
      expect(tokens.hasTokens, isFalse);
      model
        ..setLanguage('plaintext')
        ..setLanguage('test');
      expect(takeLog(), ['tokens 1-1', 'language test', 'configuration']);
      tokens.forceTokenization(1);
      expect(_show(tokens.getLineTokens(1)), '0:comment');
    });

    test('can be set by a listener of the tokens of another', () {
      final model = create('/* a */', languageId: 'plaintext');
      late final IDisposable subscription;
      subscription = model.onDidChangeTokens.listen((_) {
        subscription.dispose();
        model.setLanguage('test');
      });
      model.setLanguage('other');
      expect(model.languageId, 'test');
      expect(takeLog(), [
        'tokens 1-1',
        'tokens 1-1',
        'language test',
        'configuration',
        'language other',
        'configuration',
      ]);
      model.tokenization.forceTokenization(1);
      expect(_show(model.tokenization.getLineTokens(1)), '0:comment');
    });

    test('tells of a change of its configuration', () {
      final configurations = TestLanguageConfigurationService();
      addTearDown(configurations.dispose);
      create('a', languageConfigurationService: configurations);
      addTearDown(configurations.register('other', const .new()).dispose);
      expect(takeLog(), isEmpty);
      addTearDown(configurations.register('test', const .new()).dispose);
      expect(takeLog(), ['configuration']);
    });
  });

  test('A listener of each event of the tokens counts for the model', () {
    final model = createTextModel('a', languageId: 'test');
    addTearDown(model.dispose);
    for (final listen in <IDisposable Function()>[
      () => model.onDidChangeLanguage.listen((_) {}),
      () => model.onDidChangeLanguageConfiguration.listen((_) {}),
      () => model.onDidChangeTokens.listen((_) {}),
    ]) {
      expect(model.hasListeners, isFalse);
      final subscription = listen();
      expect(model.hasListeners, isTrue);
      subscription.dispose();
    }
  });

  group('The tokenizer in the background', () {
    test('works while the model is attached', () {
      final model = create('a\n/* b\nc');
      runIdle();
      expect(support.takeLines(), isEmpty);

      final view = model.onBeforeAttached();
      expect(model.tokenization.backgroundTokenizationState.name, 'inProgress');
      runIdle();
      expect(support.takeLines(), ['a', '/* b', 'c']);
      expect(_show(model.tokenization.getLineTokens(3)), '0:comment');
      expect(model.tokenization.backgroundTokenizationState.name, 'completed');

      model.applyEdits(const [
        SingleEditOperation(range: Range(3, 1, 3, 1), text: 'x'),
      ]);
      runIdle();
      expect(support.takeLines(), ['xc']);
      model.onBeforeDetached(view);
    });

    test('of the language gives the tokens and the states', () {
      late IBackgroundTokenizationStore store;
      final own = _Background();
      support.onCreateBackgroundTokenizer = (_, it) {
        store = it;
        return own;
      };
      final model = create('a\nb\nc');
      final tokens = model.tokenization;
      final view = model.onBeforeAttached();
      expect(idle, isEmpty, reason: 'nothing for the default one to do');

      store.setTokens(_comments({1: 1, 2: 1}));
      expect(takeLog(), ['tokens 1-2']);
      expect(_show(tokens.getLineTokens(2)), '0:comment');
      expect(tokens.hasAccurateTokensForLine(1), isFalse);

      store
        ..setEndState(1, const CommentState(isOpen: true))
        ..setEndState(2, const CommentState(isOpen: true));
      expect(tokens.hasAccurateTokensForLine(2), isTrue);
      // The tokens we have are ahead of those that come from elsewhere.
      store.setEndState(1, const CommentState(isOpen: false));
      expect(tokens.hasAccurateTokensForLine(2), isTrue);
      tokens.forceTokenization(3);
      expect(support.takeLines(), ['c']);
      expect(_show(tokens.getLineTokens(3)), '0:comment');
      // All states are known now.
      store.setEndState(3, const CommentState(isOpen: false));
      expect(tokens.hasAccurateTokensForLine(3), isTrue);

      store
        ..backgroundTokenizationFinished()
        ..backgroundTokenizationFinished();
      expect(tokens.backgroundTokenizationState.name, 'completed');
      model.onBeforeDetached(view);
      expect(own.log, isEmpty);
      model.dispose();
      expect(own.log, ['disposed']);
    });

    test('is not heard any more once the language is another', () {
      late IBackgroundTokenizationStore store;
      final own = _Background();
      support.onCreateBackgroundTokenizer = (_, it) {
        store = it;
        return own;
      };
      final model = create('a\nb')..setLanguage('plaintext');
      expect(own.log, ['disposed']);
      takeLog();
      final fonts = <Object>[];
      hear(model.onDidChangeFont, fonts.add);
      store
        ..setTokens(_comments({1: 1}))
        ..setFontInfo(.new([Annotation(OffsetRange(0, 1), _kSerif)]))
        ..setEndState(1, const CommentState(isOpen: true))
        ..backgroundTokenizationFinished();
      expect(takeLog(), isEmpty);
      expect(fonts, isEmpty);
      expect(model.tokenization.hasTokens, isFalse);
      expect(model.tokenization.backgroundTokenizationState.name, 'inProgress');
    });

    test('is not heard any more once the model is disposed of', () {
      final stores = <IBackgroundTokenizationStore>[];
      support.onCreateBackgroundTokenizer = (_, it) {
        stores.add(it);
        return _Background();
      };
      for (final onlyVerifies in [false, true]) {
        support.backgroundTokenizerShouldOnlyVerifyTokens = onlyVerifies;
        create('a').dispose();
        stores.last
          ..setTokens(_comments({1: 1}))
          ..setFontInfo(.new([Annotation(OffsetRange(0, 1), _kSerif)]))
          ..setEndState(1, const CommentState(isOpen: true))
          ..backgroundTokenizationFinished();
      }
      expect(takeLog(), isEmpty);
    });

    test('does not begin for a model that is disposed of', () {
      var count = 0;
      support.onCreateBackgroundTokenizer = (_, _) {
        count++;
        return _Background();
      };
      final model = create('a', languageId: 'plaintext')
        ..dispose()
        ..setLanguage('test');
      expect(model.languageId, 'test');
      expect(count, 0);
    });

    test('that only verifies gives no fonts to another language', () {
      final stores = <IBackgroundTokenizationStore>[];
      support
        ..backgroundTokenizerShouldOnlyVerifyTokens = true
        ..onCreateBackgroundTokenizer = (_, it) {
          stores.add(it);
          return _Background();
        };
      final model = create('a')..setLanguage('plaintext');
      final fonts = FontTokensUpdate([Annotation(OffsetRange(0, 1), _kSerif)]);
      stores.single.setFontInfo(fonts);
      expect(model.getAllDecorations(), isEmpty);
      model.setLanguage('test');
      stores.last.setFontInfo(fonts);
      expect(model.getAllDecorations(), hasLength(1));
    });

    test('can give tokens before it is there', () {
      for (final onlyVerifies in [false, true]) {
        final made = <_Background>[];
        final stores = <IBackgroundTokenizationStore>[];
        support
          ..backgroundTokenizerShouldOnlyVerifyTokens = onlyVerifies
          ..onCreateBackgroundTokenizer = (textModel, it) {
            final own = _Background();
            made.add(own);
            stores.add(it);
            if (made.length == 2) {
              // The event of the first tokens makes them begin again. One that
              // only verifies has no event, but its fonts have.
              it
                ..setTokens(_comments({1: 1}))
                ..setFontInfo(.new([Annotation(OffsetRange(0, 1), _kSerif)]));
            }
            return own;
          };
        final model = create('a');
        final subscription = onlyVerifies
            ? model.onDidChangeFont.listen((_) => model.setValue('b'))
            : model.onDidChangeTokens.listen((event) {
                if (stores.length == 2) {
                  model.setValue('b');
                }
              });
        addTearDown(subscription.dispose);
        model.tokenization.resetTokenization();
        expect(made.map((own) => own.log), [
          ['disposed'],
          ['disposed'],
          <String>[],
        ]);
        if (!onlyVerifies) {
          stores.last.backgroundTokenizationFinished();
          expect(
            model.tokenization.backgroundTokenizationState.name,
            'completed',
          );
        }
        subscription.dispose();
      }
    });

    test('that only verifies is told of tokens that differ', () {
      late IBackgroundTokenizationStore store;
      final own = _Background();
      support
        ..backgroundTokenizerShouldOnlyVerifyTokens = true
        ..onCreateBackgroundTokenizer = (_, it) {
          store = it;
          return own;
        };
      final model = create('a\nb\nc');
      final tokens = model.tokenization..forceTokenization(1);
      takeLog();

      store.setTokens(_comments({1: 1, 2: 1}));
      expect(takeLog(), isEmpty);
      expect(_show(tokens.getLineTokens(1)), '0:other');
      expect(own.log, isEmpty, reason: 'its states are not known yet');

      const code = CommentState(isOpen: false);
      store.setEndState(1, code);
      tokens
        ..getLineTokens(1)
        ..getLineTokens(2);
      expect(own.log, ['mismatch 1'], reason: 'its line 2 can still change');
      store.setEndState(2, code);
      tokens.getLineTokens(2);
      expect(own.log, ['mismatch 1'], reason: 'our line 2 can still change');
      tokens
        ..forceTokenization(2)
        ..getLineTokens(2);
      expect(own.log, ['mismatch 1', 'mismatch 2']);
      own.log.clear();
      store.backgroundTokenizationFinished();
      expect(tokens.backgroundTokenizationState.name, 'inProgress');

      // Both move with the text.
      model.applyEdits(const [
        SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x\n'),
      ]);
      tokens
        ..forceTokenization(4)
        ..getLineTokens(3);
      expect(own.log, isEmpty);
      store
        ..setEndState(1, code)
        ..setEndState(2, code)
        ..setEndState(3, code)
        ..setEndState(4, code);
      tokens.getLineTokens(3);
      expect(own.log, ['mismatch 3']);

      model.setLanguage('plaintext');
      expect(own.log, ['mismatch 3', 'disposed']);
      tokens.getLineTokens(1);
      expect(own.log, hasLength(2));
    });

    test('that only verifies is asked for the same line', () {
      late IBackgroundTokenizationStore store;
      final own = _Background();
      support
        ..backgroundTokenizerShouldOnlyVerifyTokens = true
        ..onCreateBackgroundTokenizer = (_, it) {
          store = it;
          return own;
        };
      final model = create('a\nb\nc');
      final tokens = model.tokenization..forceTokenization(1);
      final same = ContiguousMultilineTokensBuilder()
        ..add(1, .fromList([1, tokens.getLineTokens(1).getMetadata(0)]));
      store
        ..setTokens(same.finalize())
        ..setTokens(_comments({2: 1, 3: 1}))
        ..setEndState(1, const CommentState(isOpen: false));
      tokens.getLineTokens(1);
      expect(own.log, isEmpty);
    });

    test('that only verifies has to do only the lines that changed', () {
      late IBackgroundTokenizationStore store;
      final own = _Background();
      support
        ..backgroundTokenizerShouldOnlyVerifyTokens = true
        ..onCreateBackgroundTokenizer = (_, it) {
          store = it;
          return own;
        };
      const code = CommentState(isOpen: false);
      final model = create('a\nb\nc');
      store
        ..setTokens(_comments({3: 1}))
        ..setEndState(1, code)
        ..setEndState(2, code)
        ..setEndState(3, code);
      model.applyEdits(const [
        SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x\n'),
      ]);
      final tokens = model.tokenization..forceTokenization(4);
      store.setEndState(1, code);
      tokens.getLineTokens(4);
      expect(own.log, isEmpty);
      store.setEndState(2, code);
      tokens.getLineTokens(4);
      expect(own.log, ['mismatch 4']);
    });
  });

  group('A view', () {
    void show(IAttachedView view, int from, int to, {bool stabilized = true}) =>
        view.setVisibleLines([
          (startLineNumber: from, endLineNumber: to),
        ], stabilized: stabilized);

    test('gets the tokens of what it shows at once', () {
      final model = create('/*\n  a\nb\nc');
      final view = model.onBeforeAttached();
      show(view, 2, 3);
      // Guessed from the lines above with less indentation
      expect(takeLog(), ['tokens 2-3']);
      expect(_show(model.tokenization.getLineTokens(2)), '0:comment');
      support.takeLines();

      show(view, 2, 3);
      expect(support.takeLines(), isEmpty);
      show(view, 3, 9);
      expect(support.takeLines(), ['b', 'c']);
      expect(model.tokenization.hasAccurateTokensForLine(4), isFalse);
      model.onBeforeDetached(view);
    });

    test('that scrolls gets them after a while', () {
      withTime((elapse) {
        final model = create('a\nb\nc');
        final view = model.onBeforeAttached();
        show(view, 1, 1, stabilized: false);
        elapse(40);
        show(view, 2, 2, stabilized: false);
        elapse(49);
        expect(support.takeLines(), isEmpty);
        elapse(1);
        expect(takeLog(), ['tokens 2-2']);
        support.takeLines();

        show(view, 3, 3, stabilized: false);
        show(view, 3, 3);
        expect(support.takeLines(), isNotEmpty);
        elapse(100);
        expect(support.takeLines(), isEmpty);

        show(view, 1, 1, stabilized: false);
        model.onBeforeDetached(view);
        elapse(100);
        expect(support.takeLines(), isEmpty);
      });
    });

    group('that scrolls', () {
      /// How long a line takes, in microseconds.
      late int lineTime;

      setUp(() {
        lineTime = 1;
        final previous = TokenizerSyntaxTokenBackend.createBudget;
        addTearDown(() => TokenizerSyntaxTokenBackend.createBudget = previous);
        TokenizerSyntaxTokenBackend.createBudget = () => TokenizationBudget(
          createWatch: () => _CallWatch(support, () => lineTime),
        );
      });

      Future<void> nextTurn() => Future.delayed(Duration.zero);

      test('gets them before the next picture, once for all it did', () async {
        final model = create('a\n/*\nc\nd\ne');
        final view = model.onBeforeAttached();
        show(view, 1, 2, stabilized: false);
        show(view, 2, 3, stabilized: false);
        // Not while who scrolls is still at it.
        expect(takeLog(), isEmpty);
        await Future.microtask(() {});
        expect(takeLog(), ['tokens 2-3']);
        support.takeLines();

        show(view, 3, 4, stabilized: false);
        await Future.microtask(() {});
        expect(support.takeLines(), ['d']);
        // Nothing is left for later.
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(support.takeLines(), isEmpty);
        model.onBeforeDetached(view);
      });

      test(
        'gets only what takes no time, and the rest after a while',
        () async {
          final model = create('a\nb\nc\nd');
          final view = model.onBeforeAttached();
          lineTime = 5000;
          show(view, 1, 4, stabilized: false);
          await Future.microtask(() {});
          expect(support.takeLines(), ['a']);
          await Future<void>.delayed(const Duration(milliseconds: 80));
          expect(support.takeLines(), ['b', 'c', 'd']);
          model.onBeforeDetached(view);
        },
      );

      test('gets the rest also if who hears of a part shows more', () async {
        final model = create('a\nb\nc\nd\ne\nf');
        final view = model.onBeforeAttached();
        final other = model.onBeforeAttached();
        lineTime = 5000;
        var isShown = false;
        hear(model.onDidChangeTokens, (_) {
          if (!isShown) {
            isShown = true;
            show(other, 1, 1);
          }
        });
        show(view, 1, 4, stabilized: false);
        await nextTurn();
        expect(isShown, isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(support.takeLines(), ['a', 'b', 'c', 'd']);
        model
          ..onBeforeDetached(view)
          ..onBeforeDetached(other);
      });

      test('stands still if the language goes away meanwhile', () async {
        final model = create('a\nb\nc');
        final view = model.onBeforeAttached();
        show(view, 1, 2, stabilized: false);
        model.setLanguage('plain');
        await nextTurn();
        model.setLanguage('test');
        expect(support.takeLines(), ['a', 'b']);

        // Far ahead, where another call would do the lines again.
        show(view, 3, 3, stabilized: false);
        model.setLanguage('plain');
        await nextTurn();
        model.setLanguage('test');
        expect(support.takeLines(), isNotEmpty);
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(support.takeLines(), isEmpty);
        model.onBeforeDetached(view);
      });

      test('changes a guess when a comment begins above it', () async {
        final model = create(
          ([for (var i = 1; i <= 100; i++) 'x']..[46] = '/*').join('\n'),
        );
        final view = model.onBeforeAttached();
        String at(int line) => _show(model.tokenization.getLineTokens(line));
        show(view, 50, 60, stabilized: false);
        await nextTurn();
        final other = at(50);
        show(view, 45, 55, stabilized: false);
        await nextTurn();
        expect(at(49), isNot(other));
        expect(at(50), other);
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect([at(50), at(55)], everyElement(at(49)));
        // Now all of them fit.
        support.takeLines();
        show(view, 44, 54, stabilized: false);
        await nextTurn();
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(support.takeLines(), hasLength(lessThan(5)));
        model.onBeforeDetached(view);
      });

      test('gets the rest also if it goes back meanwhile', () async {
        final model = create(
          ([for (var i = 1; i <= 100; i++) 'x']..[46] = '/*').join('\n'),
        );
        final view = model.onBeforeAttached();
        String at(int line) => _show(model.tokenization.getLineTokens(line));
        show(view, 50, 60, stabilized: false);
        await nextTurn();
        await Future<void>.delayed(const Duration(milliseconds: 80));
        // There is time for some of the lines only.
        lineTime = 250;
        show(view, 45, 62, stabilized: false);
        await nextTurn();
        expect(at(50), isNot(at(60)));
        show(view, 50, 60, stabilized: false);
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(at(50), at(60));
        model.onBeforeDetached(view);
      });

      test('gets the tokens of each part between folded lines', () async {
        final model = create('a\nb\nc\nd\ne\nf');
        final view = model.onBeforeAttached()
          ..setVisibleLines(const [
            (startLineNumber: 2, endLineNumber: 2),
            (startLineNumber: 5, endLineNumber: 6),
          ], stabilized: false);
        await nextTurn();
        expect(takeLog(), ['tokens 2-2', 'tokens 5-6']);
        lineTime = 5000;
        support.takeLines();
        view.setVisibleLines(const [
          (startLineNumber: 3, endLineNumber: 4),
          (startLineNumber: 6, endLineNumber: 6),
        ], stabilized: false);
        await nextTurn();
        expect(support.takeLines(), ['c']);
        model.onBeforeDetached(view);
      });

      test(
        'gets none when it is gone, stands still or shows the same',
        () async {
          final model = create('a\nb\nc');
          final view = model.onBeforeAttached();
          show(view, 2, 2, stabilized: false);
          show(view, 3, 3);
          expect(support.takeLines(), ['c']);
          await nextTurn();
          expect(support.takeLines(), isEmpty);

          show(view, 3, 3, stabilized: false);
          await nextTurn();
          expect(support.takeLines(), isEmpty);

          show(view, 2, 2, stabilized: false);
          model.onBeforeDetached(view);
          await nextTurn();
          expect(support.takeLines(), isEmpty);
        },
      );

      test('leaves nothing for later when there is nothing to do', () async {
        var count = 0;
        void showCounted(IAttachedView view, int from, int to) => runZoned(
          () => show(view, from, to, stabilized: false),
          zoneSpecification: ZoneSpecification(
            createTimer: (_, parent, zone, delay, callback) {
              count++;
              return parent.createTimer(zone, delay, callback);
            },
            scheduleMicrotask: (_, parent, zone, callback) {
              count++;
              parent.scheduleMicrotask(zone, callback);
            },
          ),
        );
        final plain = create('a\nb', languageId: 'plain');
        final plainView = plain.onBeforeAttached();
        showCounted(plainView, 1, 2);
        expect(count, 0);
        plain.onBeforeDetached(plainView);

        final model = create('a\nb\nc');
        final view = model.onBeforeAttached();
        showCounted(view, 1, 2);
        expect(count, 2);
        await nextTurn();
        // As after a letter was typed
        showCounted(view, 1, 2);
        expect(count, 2);
        // The timer only starts anew.
        showCounted(view, 2, 3);
        showCounted(view, 3, 3);
        expect(count, 5);
        showCounted(view, 1, 2);
        await nextTurn();
        // And back again at once
        showCounted(view, 2, 3);
        showCounted(view, 1, 2);
        support.takeLines();
        await nextTurn();
        expect(support.takeLines(), isEmpty);
        model.onBeforeDetached(view);
      });

      test('gets its tokens when there is a tokenizer', () async {
        final model = create('a\nb\nc', languageId: 'later');
        final view = model.onBeforeAttached();
        show(view, 2, 3, stabilized: false);
        await nextTurn();
        expect(support.takeLines(), isEmpty);
        addTearDown(tokenizationRegistry.register('later', support).dispose);
        expect(support.takeLines(), ['b', 'c']);
        model.onBeforeDetached(view);
      });

      test('gets a guess that comes from far away after a while', () async {
        final model = create(
          ['/*', for (var i = 0; i < 1500; i++) '  x'].join('\n'),
        );
        final view = model.onBeforeAttached();
        String tokens(int line) =>
            _show(model.tokenization.getLineTokens(line));
        show(view, 1400, 1405, stabilized: false);
        await nextTurn();
        // What was looked at does not say that this is a comment.
        expect(tokens(1402), '0:other');
        show(view, 1402, 1407, stabilized: false);
        await nextTurn();
        expect(tokens(1407), '0:other');
        // Above it, and then only where it was known before
        for (final (from, to) in [(1399, 1403), (1401, 1406)]) {
          show(view, from, to, stabilized: false);
          await nextTurn();
          expect(tokens(from), '0:other');
        }
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(tokens(1402), '0:comment');
        // It is known now.
        show(view, 1403, 1410, stabilized: false);
        support.takeLines();
        await nextTurn();
        expect(tokens(1410), '0:comment');
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(support.takeLines(), hasLength(4));
        model.onBeforeDetached(view);
      });

      test('gets for each part what there is time for', () async {
        final model = create(
          ['/*', for (var i = 0; i < 1500; i++) '  x', '', 'a', 'b'].join('\n'),
        );
        final view = model.onBeforeAttached();
        String tokens(int line) =>
            _show(model.tokenization.getLineTokens(line));
        // The state is found for the second part only.
        view.setVisibleLines(const [
          (startLineNumber: 1400, endLineNumber: 1402),
          (startLineNumber: 1503, endLineNumber: 1504),
        ], stabilized: false);
        await nextTurn();
        expect(tokens(1401), '0:other');
        expect(takeLog(), ['tokens 1400-1402', 'tokens 1503-1504']);
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(tokens(1401), '0:comment');
        model.onBeforeDetached(view);
      });

      test('gets them after a language without a tokenizer', () async {
        final model = create(
          ['/*', for (var i = 0; i < 90; i++) ' x'].join('\n'),
        );
        final view = model.onBeforeAttached();
        show(view, 50, 55, stabilized: false);
        await nextTurn();
        model.setLanguage('plain');
        show(view, 70, 75, stabilized: false);
        await nextTurn();
        model.setLanguage('test');
        expect(_show(model.tokenization.getLineTokens(72)), '0:comment');
        show(view, 50, 55, stabilized: false);
        await nextTurn();
        expect(_show(model.tokenization.getLineTokens(52)), '0:comment');
        model.onBeforeDetached(view);
      });

      test('can go while it hears of them', () async {
        final model = create('a\nb\nc\nd\ne\nf');
        final view = model.onBeforeAttached();
        hear(model.onDidChangeTokens, (_) => model.dispose());
        view.setVisibleLines(const [
          (startLineNumber: 2, endLineNumber: 2),
          (startLineNumber: 5, endLineNumber: 6),
        ], stabilized: false);
        await nextTurn();
        expect(model.isDisposed, isTrue);
      });

      test('gets those of the new text after a change', () async {
        final model = create('a\nb\nc\nd');
        final view = model.onBeforeAttached();
        show(view, 3, 4, stabilized: false);
        await nextTurn();
        model.applyEdits(const [
          SingleEditOperation(range: Range(3, 1, 3, 1), text: 'x\ny'),
        ]);
        support.takeLines();
        show(view, 3, 5, stabilized: false);
        await nextTurn();
        expect(support.takeLines(), ['x', 'yc', 'd']);
        model.onBeforeDetached(view);
      });

      test(
        'has in the end the tokens of a text that nobody scrolled',
        () async {
          final random = Random(1);
          const parts = ['/*', '*/', '//', 'a', ' b', ''];
          String createLine() =>
              [for (var i = 0; i < 3; i++) parts[random.nextInt(parts.length)]]
                  .join();
          List<String> readAll(TextModel model) => [
            for (var line = 1; line <= model.lineCount; line++)
              _show(model.tokenization.getLineTokens(line)),
          ];
          for (var round = 0; round < 20; round++) {
            final text = [for (var i = 0; i < 80; i++) createLine()].join('\n');
            final expected = create(text)..tokenization.forceTokenization(80);
            final model = create(text);
            // For some of the lines the state before them is known, for others it is a
            // guess, and for some there is no time.
            final known = random.nextInt(80) + 1;
            model.tokenization.forceTokenization(known);
            final view = model.onBeforeAttached();
            for (var i = 0; i < 10; i++) {
              final from = random.nextInt(70) + 1;
              lineTime = random.nextInt(3) > 0 ? 1 : 5000;
              show(view, from, from + 9, stabilized: false);
              await nextTurn();
              if (from <= known) {
                expect(
                  readAll(model).take(known),
                  readAll(expected).take(known),
                  reason: text,
                );
              }
              if (random.nextInt(4) == 0) {
                final edit = SingleEditOperation.insert(
                  Position(random.nextInt(80) + 1, 1),
                  createLine(),
                );
                model.applyEdits([edit]);
                expected.applyEdits([edit]);
                expected.tokenization.forceTokenization(80);
                model.tokenization.forceTokenization(known);
              }
            }
            runIdle();
            expect(
              model.tokenization.backgroundTokenizationState.name,
              'completed',
            );
            expect(readAll(model), readAll(expected), reason: text);
            model.onBeforeDetached(view);
          }
        },
      );

      test('can scroll again when it hears of them', () async {
        final model = create('a\nb\nc\nd');
        final view = model.onBeforeAttached();
        late final IDisposable subscription;
        subscription = model.onDidChangeTokens.listen((_) {
          subscription.dispose();
          show(view, 4, 4, stabilized: false);
        });
        show(view, 2, 2, stabilized: false);
        await nextTurn();
        expect(support.takeLines(), ['b', 'd']);
        model.onBeforeDetached(view);
      });
    });

    test('gets them again when the tokens begin again', () {
      final model = create('a\nb\nc\nd');
      final views = [model.onBeforeAttached(), model.onBeforeAttached()];
      show(views[0], 2, 2);
      show(views[1], 4, 4);
      takeLog();
      model.tokenization.resetTokenization();
      expect(takeLog(), ['tokens 1-4', 'tokens 2-2', 'tokens 4-4']);
      model.onBeforeDetached(views[1]);
      model.tokenization.resetTokenization();
      expect(takeLog(), ['tokens 1-4', 'tokens 2-2']);
      model.onBeforeDetached(views[0]);
    });

    test('has the lines it guessed checked in the background', () {
      final own = _Background();
      support.onCreateBackgroundTokenizer = (_, _) => own;
      final model = create('a\nb\nc\nd');
      final view = model.onBeforeAttached();
      show(view, 3, 4);
      expect(own.log, ['3-5']);
      own.log.clear();
      model.tokenization.forceTokenization(4);
      show(view, 1, 4);
      expect(own.log, isEmpty);
      model.onBeforeDetached(view);
    });

    test('is not in the way of a listener that takes lines away', () {
      for (final edit in <void Function(TextModel)>[
        (model) => model.setValue('x'),
        (model) => model.applyEdits(const [
          SingleEditOperation(range: Range(1, 1, 4, 1), text: null),
        ]),
      ]) {
        final model = create('a\nb\nc\nd');
        final view = model.onBeforeAttached();
        late final IDisposable subscription;
        subscription = model.onDidChangeTokens.listen((_) {
          subscription.dispose();
          edit(model);
        });
        show(view, 3, 4);
        expect(model.lineCount, 1);
        runIdle();
        expect(
          model.tokenization.backgroundTokenizationState.name,
          'completed',
        );
        expect(model.tokenization.hasAccurateTokensForLine(1), isTrue);
        model.onBeforeDetached(view);
      }
    });

    test('finishes the tokens when it shows the last of them', () {
      final model = create('a\nb');
      final view = model.onBeforeAttached();
      show(view, 1, 2);
      expect(model.tokenization.backgroundTokenizationState.name, 'completed');
      model.onBeforeDetached(view);
    });

    test('can come to a model that a listener disposes of', () {
      final model = create('a');
      addTearDown(
        model.onDidChangeAttached.listen((_) => model.dispose()).dispose,
      );
      final view = model.onBeforeAttached();
      expect(model.isDisposed, isTrue);
      show(view, 1, 1);
      model.onBeforeDetached(view);
    });

    test('can leave a model that was disposed of', () {
      final model = create('a');
      final view = model.onBeforeAttached();
      model
        ..dispose()
        ..onBeforeDetached(view);
      expect(model.isAttachedToEditor, isFalse);
    });
  });

  group('The semantic tokens', () {
    test('lie above those of the syntax', () {
      final model = create('abc\nde');
      final tokens = model.tokenization
        ..setSemanticTokens([_semantic(1, 1, 2)], isComplete: false);
      expect(takeLog(), ['semantic 1-2']);
      expect(tokens.getLineTokens(1).count, 3);
      expect(tokens.hasSomeSemanticTokens, isTrue);
      expect(tokens.hasCompleteSemanticTokens, isFalse);

      tokens.setPartialSemanticTokens(const Range(2, 1, 2, 3), [
        _semantic(2, 0, 1),
      ]);
      expect(takeLog(), ['semantic 2-2']);
      expect(tokens.getLineTokens(2).count, 2);

      tokens.setSemanticTokens([_semantic(1, 0, 2)], isComplete: true);
      expect(tokens.hasCompleteSemanticTokens, isTrue);
      expect(tokens.getLineTokens(1).count, 2);
      takeLog();
      tokens.setPartialSemanticTokens(const Range(1, 1, 1, 3), const []);
      expect(takeLog(), isEmpty);
      expect(tokens.getLineTokens(1).count, 2);

      tokens.setSemanticTokens(null, isComplete: false);
      expect(takeLog(), ['tokens 1-2']);
      expect(tokens.hasSomeSemanticTokens, isFalse);
    });

    test('move with the text', () {
      final model = create('a bc');
      final tokens = model.tokenization
        ..setSemanticTokens([_semantic(1, 2, 4)], isComplete: true);
      model.applyEdits(const [
        SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x\ny'),
      ]);
      expect(tokens.getLineTokens(1).count, 1);
      expect(tokens.getLineTokens(2).getStartOffset(1), 3);
      model.applyEdits(const [
        SingleEditOperation(range: Range(2, 2, 2, 2), text: 'xyz\nw'),
      ]);
      final line = tokens.getLineTokens(3);
      expect(model.getLineContent(3), 'wa bc');
      expect(
        [for (var i = 0; i < line.count; i++) line.getEndOffset(i)],
        [3, 5],
      );
      model.setEol(.crlf);
      expect(tokens.hasSomeSemanticTokens, isTrue);
      model.setValue('a bc');
      expect(tokens.hasSomeSemanticTokens, isFalse);
    });
  });

  group('The fonts of tokens', () {
    late IBackgroundTokenizationStore store;
    late TextModel model;

    void create(String text) {
      support.onCreateBackgroundTokenizer = (_, it) {
        store = it;
        return _Background();
      };
      model = createTextModel(text, languageId: 'test');
      addTearDown(model.dispose);
      // The first question makes the tree of the brackets and tells of it.
      model.getAllDecorations();
      hear(model.onDidChangeLineHeight, (event) {
        log.add(
          'height ${[for (final change in event.changes) '${change.lineNumber}:${change.lineHeightMultiplier?.round()}'].join(' ')}',
        );
      });
      hear(model.onDidChangeFont, (event) {
        log.add(
          'font ${[for (final change in event.changes) change.lineNumber].join(' ')}',
        );
      });
      hear(model.onDidChangeDecorations, (_) => log.add('decorations'));
    }

    void setFont(int start, int end, FontTokenOption? font) =>
        store.setFontInfo(.new([Annotation(OffsetRange(start, end), font)]));

    List<String> show(List<ModelDecoration> decorations) => [
      for (final ModelDecoration(:range, :options) in decorations)
        '$range ${options.inlineClassName}',
    ];

    test('are decorations of the model', () {
      create('ab\ncd');
      expect(model.getAllDecorations(), isEmpty);
      setFont(3, 5, _kSerif);
      expect(takeLog(), ['decorations', 'font 2', 'decorations']);
      const serif = '[2,1 -> 2,3] font-decoration-noto-serif-1-5';
      expect(show(model.getAllDecorations()), [serif]);
      expect(show(model.getLineDecorations(2)), [serif]);
      expect(show(model.getLineDecorations(1)), isEmpty);
      expect(show(model.getDecorationsInRange(const Range(2, 1, 2, 2))), [
        serif,
      ]);
      expect(
        model.getDecorationsInRange(
          const Range(2, 1, 2, 2),
          filterFontDecorations: true,
        ),
        isEmpty,
      );
      final options = model.getAllDecorations().single.options;
      expect((options.affectsFont, options.lineHeight), (true, null));
    });

    test('can make a line higher', () {
      create('ab\ncd');
      setFont(0, 1, const FontTokenOption(lineHeightMultiplier: 2));
      expect(takeLog(), ['height 1:2', 'decorations', 'font 1', 'decorations']);
      final decoration = model.getCustomLineHeightsDecorations().single;
      expect(decoration.options.lineHeight, 2);
      expect(decoration.options.affectsFont, isFalse);
      expect(decoration.options.inlineClassName, 'font-decoration-default-0');
      // It has no font that could be left out.
      expect(
        model.getAllDecorations(filterFontDecorations: true),
        hasLength(1),
      );

      setFont(0, 1, null);
      expect(takeLog(), [
        'height 1:null',
        'decorations',
        'font 1',
        'decorations',
      ]);
      expect(model.getAllDecorations(), isEmpty);
    });

    test('can give a line its normal height', () {
      create('ab');
      setFont(0, 1, const FontTokenOption(lineHeightMultiplier: 1));
      expect(takeLog().first, 'height 1:1');
    });

    test('have a class for each family and size', () {
      expect(
        [
          classNameForFontTokenDecorations('', 0),
          classNameForFontTokenDecorations('A_b 9', 1.5),
          classNameForFontTokenDecorations('é', .infinity),
        ],
        [
          'font-decoration-default-0',
          'font-decoration-a_b-9-1-5',
          'font-decoration---Infinity',
        ],
      );
    });

    test('move with the text and go away with it', () {
      create('ab\ncd');
      setFont(3, 5, _kSerif);
      takeLog();
      model.applyEdits(const [
        SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x\n'),
      ]);
      expect(takeLog(), ['decorations']);
      expect('${model.getAllDecorations().single.range}', '[3,1 -> 3,3]');
      model.applyEdits(const [
        SingleEditOperation(range: Range(2, 1, 3, 3), text: null),
      ]);
      expect(takeLog(), ['height 2:null', 'font 2', 'decorations']);
      expect(model.getAllDecorations(), isEmpty);
    });

    test('come also from a tokenizer that only verifies', () {
      support.backgroundTokenizerShouldOnlyVerifyTokens = true;
      create('ab');
      setFont(0, 2, const FontTokenOption(fontFamily: 'Serif'));
      expect(show(model.getAllDecorations()), [
        '[1,1 -> 1,3] font-decoration-serif-0',
      ]);
    });
  });
}

const _kSerif = FontTokenOption(
  fontFamily: ' Noto Serif',
  fontSizeMultiplier: 1.5,
);

String _show(LineTokens tokens) => [
  for (var i = 0; i < tokens.count; i++)
    '${tokens.getStartOffset(i)}:${tokens.getStandardTokenType(i).name}',
].join(' ');

/// One token for a comment in each line, up to the given offset.
List<ContiguousMultilineTokens> _comments(Map<int, int> lengths) {
  final builder = ContiguousMultilineTokensBuilder();
  for (final MapEntry(key: line, value: length) in lengths.entries) {
    builder.add(
      line,
      .fromList([
        length,
        StandardTokenType.comment.index << kTokenTypeOffset | 1,
      ]),
    );
  }
  return builder.finalize();
}

SparseMultilineTokens _semantic(int line, int start, int end) =>
    SparseMultilineTokens(line, .fromList([0, start, end, 1 << 15 | 16]));

class _Background implements IBackgroundTokenizer {
  final List<String> log = [];

  @override
  void requestTokens(int startLineNumber, int endLineNumberExclusive) =>
      log.add('$startLineNumber-$endLineNumberExclusive');

  @override
  void reportMismatchingTokens(int lineNumber) =>
      log.add('mismatch $lineNumber');

  @override
  void dispose() => log.add('disposed');
}

class _BrokenTokenizer extends CommentTokenizer {
  @override
  IState getInitialState() => throw StateError('broken');
}

class _Cancel(final void Function() _cancel) implements IDisposable {
  @override
  void dispose() => _cancel();
}

/// A watch that only goes on when a line is tokenized.
class _CallWatch(final CommentTokenizer _tokenizer, final int Function() _cost)
    implements Stopwatch {
  int _calls = 0;
  int _elapsed = 0;

  @override
  void start() {}

  @override
  int get elapsedMicroseconds {
    _elapsed += (_tokenizer.calls - _calls) * _cost();
    _calls = _tokenizer.calls;
    return _elapsed;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
