// Upstream: src/vs/editor/test/browser/viewModel/viewModelDecorations.test.ts
import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/model/tokens/annotations.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_model/inline_decorations.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';
import 'package:test/test.dart';

import '../../common/core/random.dart';
import '../../common/modes/test_language_configuration_service.dart';
import '../../common/test_text_model.dart';
import '../../common/test_tokenization_support.dart';
import 'test_view_model.dart';

/// Lines of a view model as a range.
extension on ViewModel {
  Range viewport(int from, int to) =>
      Range(from, getLineMinColumn(from), to, getLineMaxColumn(to));

  /// Those of the line [lineNumber] in the lines from [from] to [to].
  List<InlineDecoration> inlineDecorations(int from, int to, int lineNumber) =>
      getViewportViewLineRenderingData(
        viewport(from, to),
        lineNumber,
      ).inlineDecorations;
}

/// Notes for which ranges somebody asks for the decorations.
class _SpiedTextModel(String text) extends TextModel {
  this
    : super(
        source: createTextBufferFactory(text),
        languageId: 'plaintext',
        creationOptions: kDefaultTextModelCreationOptions,
        undoRedoService: createTestUndoRedoService(),
        languageService: TestLanguageService(),
        languageConfigurationService: TestLanguageConfigurationService(),
      );

  List<Range> reads = [];

  @override
  List<ModelDecoration> getDecorationsInRange(
    Range range, {
    int ownerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    bool onlyMinimapDecorations = false,
    bool onlyMarginDecorations = false,
  }) {
    reads.add(range);
    return super.getDecorationsInRange(
      range,
      ownerId: ownerId,
      filterOutValidation: filterOutValidation,
      filterFontDecorations: filterFontDecorations,
      onlyMinimapDecorations: onlyMinimapDecorations,
      onlyMarginDecorations: onlyMarginDecorations,
    );
  }
}

/// Keeps the store through which it can report the fonts of tokens.
class _Tokenizer()
    extends TestTokenizationSupport
    implements IBackgroundTokenizer {
  this : super((line, state) => (tokens: const [0, 0], endState: state));

  late IBackgroundTokenizationStore store;

  @override
  IBackgroundTokenizer createBackgroundTokenizer(
    ITextModel textModel,
    IBackgroundTokenizationStore store,
  ) {
    this.store = store;
    return this;
  }

  @override
  void requestTokens(int startLineNumber, int endLineNumberExclusive) {}

  @override
  void reportMismatchingTokens(int lineNumber) {}

  @override
  void dispose() {}
}

void main() {
  final wrapped = EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 13);
  const wrappedText = ['hello world, this is a buffer that will be wrapped'];

  void expectWrapped(ViewModel viewModel) => expect(
    [for (var i = 1; i <= 5; i++) viewModel.getLineContent(i)],
    ['hello world, ', 'this is a ', 'buffer that ', 'will be ', 'wrapped'],
  );

  group('ViewModelDecorations', () {
    test('getDecorationsViewportData', () {
      testViewModel(wrappedText, wrapped, (viewModel, model, _) {
        expectWrapped(viewModel);

        // VIEWPORT will be (1,14) -> (1,36)
        const ranges = [
          // completely before viewport
          Range(1, 2, 1, 3),
          // starts before viewport, ends at viewport start
          Range(1, 2, 1, 14),
          // starts before viewport, ends inside viewport
          Range(1, 2, 1, 15),
          // starts before viewport, ends at viewport end
          Range(1, 2, 1, 36),
          // starts before viewport, ends after viewport
          Range(1, 2, 1, 51),
          // starts at viewport start, ends at viewport start (will not be visible on view line 2)
          Range(1, 14, 1, 14),
          // starts at viewport start, ends inside viewport
          Range(1, 14, 1, 16),
          // starts at viewport start, ends at viewport end
          Range(1, 14, 1, 36),
          // starts at viewport start, ends after viewport
          Range(1, 14, 1, 51),
          // starts inside viewport, ends inside viewport
          Range(1, 16, 1, 18),
          // starts inside viewport, ends at viewport end
          Range(1, 16, 1, 36),
          // starts inside viewport, ends after viewport
          Range(1, 16, 1, 51),
          // starts at viewport end, ends at viewport end
          Range(1, 36, 1, 36),
          // starts at viewport end, ends after viewport
          Range(1, 36, 1, 51),
          // starts after viewport, ends after viewport
          Range(1, 40, 1, 51),
        ];
        model.deltaDecorations([], [
          for (final (i, range) in ranges.indexed)
            ModelDeltaDecoration(
              range: range,
              options: ModelDecorationOptions(
                description: 'test',
                className: 'dec${i + 1}',
                inlineClassName: 'i-dec${i + 1}',
                beforeContentClassName: 'b-dec${i + 1}',
                afterContentClassName: 'a-dec${i + 1}',
              ),
            ),
        ]);

        expect(
          [
            for (final decoration in viewModel.getDecorationsInViewport(
              viewModel.viewport(2, 3),
            ))
              ?decoration.options.className,
          ],
          [for (var i = 1; i <= 14; i++) 'dec$i'],
        );

        // view line 1: (1,1 -> 1,14)
        expect(viewModel.inlineDecorations(1, 2, 1), const [
          InlineDecoration(Range(1, 2, 1, 3), 'i-dec1', .regular),
          InlineDecoration(Range(1, 2, 1, 2), 'b-dec1', .before),
          InlineDecoration(Range(1, 3, 1, 3), 'a-dec1', .after),
          InlineDecoration(Range(1, 2, 1, 14), 'i-dec2', .regular),
          InlineDecoration(Range(1, 2, 1, 2), 'b-dec2', .before),
          InlineDecoration(Range(1, 14, 1, 14), 'a-dec2', .after),
          InlineDecoration(Range(1, 2, 2, 2), 'i-dec3', .regular),
          InlineDecoration(Range(1, 2, 1, 2), 'b-dec3', .before),
          InlineDecoration(Range(1, 2, 3, 13), 'i-dec4', .regular),
          InlineDecoration(Range(1, 2, 1, 2), 'b-dec4', .before),
          InlineDecoration(Range(1, 2, 5, 8), 'i-dec5', .regular),
          InlineDecoration(Range(1, 2, 1, 2), 'b-dec5', .before),
        ]);
        // view line 2: (1,14 -> 1,24)
        expect(viewModel.inlineDecorations(2, 3, 2), const [
          InlineDecoration(Range(1, 2, 2, 2), 'i-dec3', .regular),
          InlineDecoration(Range(2, 2, 2, 2), 'a-dec3', .after),
          InlineDecoration(Range(1, 2, 3, 13), 'i-dec4', .regular),
          InlineDecoration(Range(1, 2, 5, 8), 'i-dec5', .regular),
          InlineDecoration(Range(2, 1, 2, 1), 'i-dec6', .regular),
          InlineDecoration(Range(2, 1, 2, 1), 'b-dec6', .before),
          InlineDecoration(Range(2, 1, 2, 1), 'a-dec6', .after),
          InlineDecoration(Range(2, 1, 2, 3), 'i-dec7', .regular),
          InlineDecoration(Range(2, 1, 2, 1), 'b-dec7', .before),
          InlineDecoration(Range(2, 3, 2, 3), 'a-dec7', .after),
          InlineDecoration(Range(2, 1, 3, 13), 'i-dec8', .regular),
          InlineDecoration(Range(2, 1, 2, 1), 'b-dec8', .before),
          InlineDecoration(Range(2, 1, 5, 8), 'i-dec9', .regular),
          InlineDecoration(Range(2, 1, 2, 1), 'b-dec9', .before),
          InlineDecoration(Range(2, 3, 2, 5), 'i-dec10', .regular),
          InlineDecoration(Range(2, 3, 2, 3), 'b-dec10', .before),
          InlineDecoration(Range(2, 5, 2, 5), 'a-dec10', .after),
          InlineDecoration(Range(2, 3, 3, 13), 'i-dec11', .regular),
          InlineDecoration(Range(2, 3, 2, 3), 'b-dec11', .before),
          InlineDecoration(Range(2, 3, 5, 8), 'i-dec12', .regular),
          InlineDecoration(Range(2, 3, 2, 3), 'b-dec12', .before),
        ]);
        // view line 3 (24 -> 36)
        expect(viewModel.inlineDecorations(2, 3, 3), const [
          InlineDecoration(Range(1, 2, 3, 13), 'i-dec4', .regular),
          InlineDecoration(Range(3, 13, 3, 13), 'a-dec4', .after),
          InlineDecoration(Range(1, 2, 5, 8), 'i-dec5', .regular),
          InlineDecoration(Range(2, 1, 3, 13), 'i-dec8', .regular),
          InlineDecoration(Range(3, 13, 3, 13), 'a-dec8', .after),
          InlineDecoration(Range(2, 1, 5, 8), 'i-dec9', .regular),
          InlineDecoration(Range(2, 3, 3, 13), 'i-dec11', .regular),
          InlineDecoration(Range(3, 13, 3, 13), 'a-dec11', .after),
          InlineDecoration(Range(2, 3, 5, 8), 'i-dec12', .regular),
        ]);
      });
    });

    test('issue #17208: Problem scrolling in 1.8.0', () {
      testViewModel(wrappedText, wrapped, (viewModel, model, _) {
        expectWrapped(viewModel);
        model.deltaDecorations([], [
          ModelDeltaDecoration(
            range: const Range(1, 50, 1, 51),
            options: ModelDecorationOptions(
              description: 'test',
              beforeContentClassName: 'dec1',
            ),
          ),
        ]);

        expect(
          viewModel
              .getDecorationsInViewport(viewModel.viewport(2, 3))
              .where((d) => d.options.beforeContentClassName != null),
          isEmpty,
        );
        expect(viewModel.inlineDecorations(2, 3, 2), isEmpty);
        expect(viewModel.inlineDecorations(2, 3, 3), isEmpty);
      });
    });

    test(
      'issue #37401: Allow both before and after decorations on empty line',
      () {
        testViewModel([''], EditorOptions(), (viewModel, model, _) {
          model.deltaDecorations([], [
            ModelDeltaDecoration(
              range: const Range(1, 1, 1, 1),
              options: ModelDecorationOptions(
                description: 'test',
                beforeContentClassName: 'before1',
                afterContentClassName: 'after1',
              ),
            ),
          ]);
          expect(viewModel.inlineDecorations(1, 1, 1), const [
            InlineDecoration(Range(1, 1, 1, 1), 'before1', .before),
            InlineDecoration(Range(1, 1, 1, 1), 'after1', .after),
          ]);
        });
      },
    );

    final lines = [for (var i = 1; i <= 100; i++) 'line $i'];

    test('scrolling reads the model decorations of a wider range once, an edit reads exactly the viewport', () {
      final model = _SpiedTextModel(lines.join('\n'));
      testViewModelOfModel(model, EditorOptions(), (viewModel, _, _) {
        List<Range> read(int from, int to) {
          model.reads = [];
          viewModel.getDecorationsInViewport(viewModel.viewport(from, to));
          return model.reads;
        }

        expect(read(1, 10), const [Range(1, 1, 10, 8)]);
        expect(read(2, 11), const [Range(1, 1, 21, 8)]);
        expect(read(5, 14), isEmpty);
        expect(read(12, 21), isEmpty);
        expect(read(13, 22), const [Range(3, 1, 32, 8)]);
        model.applyEdits(const [
          SingleEditOperation(range: Range(15, 1, 15, 1), text: 'x'),
        ]);
        expect(read(13, 22), const [Range(13, 1, 22, 8)]);
        expect(read(14, 23), const [Range(4, 1, 33, 8)]);
        expect(read(60, 69), const [Range(60, 1, 69, 8)]);
        expect(read(61, 70), const [Range(51, 1, 80, 8)]);
      });
      model.dispose();
    });

    test('a viewport read while an edit is being reported is not answered from decorations read before the edit', () {
      testViewModel(lines, EditorOptions(), (viewModel, model, _) {
        List<String?> read(int from, int to) => [
          for (final decoration in viewModel.getDecorationsInViewport(
            viewModel.viewport(from, to),
          ))
            decoration.options.className,
        ];
        model.deltaDecorations([], [
          ModelDeltaDecoration(
            range: const Range(25, 1, 25, 5),
            options: ModelDecorationOptions(
              description: 'test',
              className: 'moved',
            ),
          ),
        ]);
        read(1, 10);
        read(2, 11);

        // Content change listeners run before the model reports that the edit
        // moved the decorations.
        var classNames = <String?>[];
        final listener = model.onDidChangeContent.listen(
          (_) => classNames = read(3, 12),
        );
        model.applyEdits(const [
          SingleEditOperation(range: Range(1, 1, 16, 1), text: ''),
        ]);
        listener.dispose();

        expect(classNames, ['moved']);
      });
    });

    test('scrolling up in a wrapped line loses what decorates it from behind the viewport', () {
      testViewModel(wrappedText, wrapped, (viewModel, model, _) {
        expectWrapped(viewModel);
        model.deltaDecorations(const [], [
          ModelDeltaDecoration(
            range: const Range(1, 46, 1, 48),
            options: ModelDecorationOptions(
              description: 'test',
              isWholeLine: true,
              inlineClassName: 'a',
            ),
          ),
        ]);
        List<int> read(int from, int to) => [
          for (var line = from; line <= to; line++)
            viewModel.inlineDecorations(from, to, line).length,
        ];
        expect(read(1, 4), [0, 0, 0, 0]);
        expect(read(2, 5), [1, 1, 1, 1]);
        expect(read(1, 4), [0, 0, 0, 0]);
      });
    });

    test('the same in a line that begins with injected text', () {
      testViewModel(['a', ...wrappedText], wrapped, (viewModel, model, _) {
        model.deltaDecorations(const [], [
          ModelDeltaDecoration(
            range: const Range(2, 1, 2, 2),
            options: ModelDecorationOptions(
              description: 'test',
              before: InjectedTextOptions(content: 'x' * 39),
            ),
          ),
          ModelDeltaDecoration(
            range: const Range(2, 46, 2, 48),
            options: ModelDecorationOptions(
              description: 'test',
              isWholeLine: true,
              inlineClassName: 'a',
            ),
          ),
        ]);
        final count = viewModel.lineCount;
        Set<int> read(int from, int to) => {
          for (var line = math.max(2, from); line <= to; line++)
            viewModel.inlineDecorations(from, to, line).length,
        };
        expect(viewModel.getLineContent(2), 'x' * 13);
        expect(read(1, count - 1), {0});
        expect(read(2, count), {1});
        expect(read(1, count - 1), {0});
      });
    });

    test('scrolling up loses the decorations of hidden lines below', () {
      testViewModel(
        ['1', '2', 'abc', 'hidden', '5', '6', '7', '8'],
        EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 10),
        (viewModel, model, _) {
          model.deltaDecorations(const [], [
            ModelDeltaDecoration(
              range: const Range(3, 3, 3, 4),
              options: ModelDecorationOptions(
                description: 'test',
                after: InjectedTextOptions(content: 'x' * 30),
              ),
            ),
            ModelDeltaDecoration(
              range: const Range(4, 2, 4, 4),
              options: ModelDecorationOptions(
                description: 'test',
                inlineClassName: 'a',
              ),
            ),
          ]);
          viewModel.setHiddenAreas(const [Range(4, 1, 4, 1)]);
          List<int> read(int from, int to) => [
            for (var line = from; line <= to; line++)
              viewModel.inlineDecorations(from, to, line).length,
          ];
          final fresh = read(1, 6);
          expect(viewModel.getLineContent(6), 'xxx');
          read(2, 7);
          expect(read(3, 8), contains(1));
          expect(read(1, 6), fresh);
        },
      );
    });

    test('scrolling inside of a long injected text goes beyond the lines that were read', () {
      testViewModel(['a'], wrapped, (viewModel, model, _) {
        model.deltaDecorations(const [], [
          ModelDeltaDecoration(
            range: const Range(1, 1, 1, 2),
            options: ModelDecorationOptions(
              description: 'test',
              isWholeLine: true,
              inlineClassName: 'a',
              after: InjectedTextOptions(content: 'x' * 200),
            ),
          ),
        ]);
        // All these lines are at the end of the same line of the text.
        for (final from in const [1, 2, 6, 10, 3]) {
          expect([
            for (var line = from; line <= from + 3; line++)
              viewModel.inlineDecorations(from, from + 3, line).length,
          ], everyElement(1));
        }
      });
    });

    test('the decorations of a viewport equal those read for exactly that viewport', () {
      for (var seed = 0; seed < 100; seed++) {
        _checkWhileScrolling(seed);
      }
    });
  });
}

/// Scrolls, edits, decorates and folds a random model with brackets and font
/// tokens, and checks that the decorations of every viewport equal those that a
/// second view model of the model, with the same hidden lines, reads for exactly
/// that viewport.
void _checkWhileScrolling(int seed) {
  final random = Random(seed);
  const languageId = 'testLanguage';
  final configurations = TestLanguageConfigurationService();
  final brackets = configurations.register(
    languageId,
    const LanguageConfiguration(
      brackets: [(open: '{', close: '}'), (open: '(', close: ')')],
    ),
  );
  final tokenizer = _Tokenizer();
  final registration = tokenizationRegistry.register(languageId, tokenizer);
  final model = createTextModel(
    [
      for (var i = random.nextIntRange(10, 60); i > 0; i--)
        random.nextString(random.nextIntRange(0, 30), 'ab  {}()'),
    ].join('\n'),
    languageId: languageId,
    languageConfigurationService: configurations,
  );
  final options = random.nextIntRange(0, 3) == 0
      ? EditorOptions()
      : EditorOptions(
          wordWrap: .wordWrapColumn,
          wordWrapColumn: random.nextIntRange(4, 20),
        );

  testViewModelOfModel(model, options, (viewModel, _, _) {
    testViewModelOfModel(model, options, (reference, _, configuration) {
      // What the view reads for a viewport: its decorations and the rendering
      // data of its lines. Each view model has its own tracked ranges (for its
      // cursors and its viewport), which render nothing, so they're left out.
      List<Object?> readViewport(ViewModel viewModel, Range viewport) => [
        for (final (:range, :options)
            in viewModel
                .getDecorationsInViewport(viewport)
                .map((d) => (range: d.range, options: d.options)))
          if (!options.description.startsWith('tracked-range'))
            (range, options),
        for (
          var line = viewport.startLineNumber;
          line <= viewport.endLineNumber;
          line++
        ) ...[
          viewModel
              .getViewportViewLineRenderingData(viewport, line)
              .inlineDecorations,
          viewModel
              .getViewportViewLineRenderingData(viewport, line)
              .hasVariableFonts,
          viewModel
              .getViewportViewLineRenderingData(viewport, line)
              .textDirection,
          viewModel.getLineContent(line),
        ],
      ];
      List<Object?> readExactlyViewport(Range viewport) {
        // Changing how validation decorations render (to the same effect) makes
        // the reference view model forget the decorations it read, so that it
        // reads those of exactly this viewport.
        configuration
          ..updateOptions(EditorOptions(renderValidationDecorations: .on))
          ..updateOptions(
            EditorOptions(renderValidationDecorations: .editable),
          );
        return readViewport(reference, viewport);
      }

      Position randomPosition() {
        final line = random.nextIntRange(1, model.lineCount + 1);
        return Position(
          line,
          random.nextIntRange(1, model.getLineMaxColumn(line) + 1),
        );
      }

      Range randomRange() {
        final start = randomPosition();
        return switch (random.nextIntRange(0, 4)) {
          0 => .fromPositions(start),
          1 => Range(
            start.lineNumber,
            1,
            math.min(
              model.lineCount,
              start.lineNumber + random.nextIntRange(1, 4),
            ),
            1,
          ),
          _ => .fromPositions(start, randomPosition()),
        };
      }

      var decorationCount = 0;
      ModelDeltaDecoration randomDecoration() {
        final name = 'd${decorationCount++}';
        const description = 'test';
        return ModelDeltaDecoration(
          range: randomRange(),
          options: switch (random.nextIntRange(0, 7)) {
            0 => ModelDecorationOptions(
              description: description,
              className: name,
            ),
            1 => ModelDecorationOptions(
              description: description,
              inlineClassName: name,
            ),
            2 => ModelDecorationOptions(
              description: description,
              beforeContentClassName: name,
              afterContentClassName: name,
            ),
            3 => ModelDecorationOptions(
              description: description,
              isWholeLine: true,
              inlineClassName: name,
            ),
            4 => ModelDecorationOptions(
              description: description,
              inlineClassName: name,
              affectsFont: true,
            ),
            5 => ModelDecorationOptions(
              description: description,
              after: InjectedTextOptions(content: 'xy', inlineClassName: name),
            ),
            _ => ModelDecorationOptions(
              description: description,
              glyphMarginClassName: name,
            ),
          },
        );
      }

      final decorationIds = model.deltaDecorations([], [
        for (var i = random.nextIntRange(0, 30); i > 0; i--) randomDecoration(),
      ]).toList();
      final viewportLineCount = random.nextIntRange(2, 12);
      var from = 1;
      for (var step = 0; step < 50; step++) {
        switch (random.nextIntRange(0, 11)) {
          case 0:
            model.applyEdits([
              SingleEditOperation(
                range: randomRange(),
                text: random.nextString(random.nextIntRange(0, 4), 'a {}()\n'),
              ),
            ]);
          case 1:
            if (decorationIds.isNotEmpty && random.nextIntRange(0, 2) == 0) {
              final index = random.nextIntRange(0, decorationIds.length);
              model.deltaDecorations([decorationIds.removeAt(index)], []);
            } else {
              decorationIds.addAll(
                model.deltaDecorations([], [randomDecoration()]),
              );
            }
          case 2:
            final start = random.nextIntRange(1, model.lineCount + 1);
            final hiddenAreas = random.nextIntRange(0, 2) == 0
                ? const <Range>[]
                : [
                    Range(
                      start,
                      1,
                      math.min(
                        model.lineCount,
                        start + random.nextIntRange(0, 5),
                      ),
                      1,
                    ),
                  ];
            viewModel.setHiddenAreas(hiddenAreas);
            reference.setHiddenAreas(hiddenAreas);
          case 3:
            // A font token, sometimes up to the start of the next line (as
            // typing Enter at its end leaves it).
            final line = random.nextIntRange(1, model.lineCount + 1);
            final lineStart = model.getOffsetAt(Position(line, 1));
            final lineEnd = model.getOffsetAt(
              Position(line, model.getLineMaxColumn(line)),
            );
            final start = random.nextIntRange(lineStart, lineEnd + 1);
            final toNextLine =
                line < model.lineCount &&
                (start == lineEnd || random.nextIntRange(0, 2) == 0);
            if (toNextLine || start < lineEnd) {
              final end = toNextLine
                  ? model.getOffsetAt(Position(line + 1, 1))
                  : random.nextIntRange(start + 1, lineEnd + 1);
              tokenizer.store.setFontInfo(
                FontTokensUpdate([
                  Annotation(
                    OffsetRange(start, end),
                    random.nextIntRange(0, 4) == 0
                        ? null
                        : random.nextIntRange(0, 2) == 0
                        ? const FontTokenOption(fontSizeMultiplier: 1.5)
                        : const FontTokenOption(lineHeightMultiplier: 1.5),
                  ),
                ]),
              );
            }
          case 4:
            from = random.nextIntRange(1, viewModel.lineCount + 1);
          default:
            from += random.nextIntRange(-3, 4);
        }

        final lineCount = viewModel.lineCount;
        from = math.max(1, math.min(from, lineCount - viewportLineCount + 1));
        final viewport = viewModel.viewport(
          from,
          math.min(lineCount, from + viewportLineCount - 1),
        );
        expect(
          readViewport(viewModel, viewport),
          readExactlyViewport(viewport),
          reason: 'seed $seed, step $step, viewport $viewport',
        );
      }
    });
  });
  model.dispose();
  registration.dispose();
  brackets.dispose();
  configurations.dispose();
}
