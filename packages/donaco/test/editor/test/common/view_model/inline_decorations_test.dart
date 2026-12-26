// Upstream: src/vs/editor/test/common/viewModel/inlineDecorations.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/coordinates_converter.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/model_line_projection_data.dart';
import 'package:donaco/src/editor/common/view_model/inline_decorations.dart';
import 'package:donaco/src/editor/common/view_model/view_model_decoration.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../test_text_model.dart';
import '../test_tokenization_support.dart';

/// Writes down how it is asked for places in the view.
class _RecordingConverter(super._model) extends IdentityCoordinatesConverter {
  final List<Object> calls = [];

  @override
  Position convertModelPositionToViewPosition(
    Position modelPosition, {
    PositionAffinity? affinity,
    bool allowZeroLineNumber = false,
    bool belowHiddenRanges = false,
  }) {
    calls.add((modelPosition, affinity, belowHiddenRanges));
    return super.convertModelPositionToViewPosition(modelPosition);
  }

  @override
  Range convertModelRangeToViewRange(
    Range modelRange, {
    PositionAffinity? affinity,
  }) {
    calls.add((modelRange, affinity));
    return super.convertModelRangeToViewRange(modelRange);
  }
}

/// A computer for a view that shows [text] as it is, with these decorations.
InlineModelDecorationsComputer _createComputer(
  String text,
  List<ModelDecoration> decorations, {
  void Function({required bool onlyMinimapDecorations})? onRead,
}) {
  final model = createTextModel(text);
  addTearDown(model.dispose);
  return InlineModelDecorationsComputer(
    (viewRange, {required onlyMinimapDecorations}) {
      onRead?.call(onlyMinimapDecorations: onlyMinimapDecorations);
      return decorations;
    },
    model,
    IdentityCoordinatesConverter(model),
  );
}

ModelDecoration _createDecoration(
  String id,
  Range range, {
  String? inlineClassName,
  bool inlineClassNameAffectsLetterSpacing = false,
  String? beforeContentClassName,
  String? afterContentClassName,
  bool affectsFont = false,
  bool isWholeLine = false,
  bool hideInStringTokens = false,
}) => ModelDecoration(
  id: id,
  ownerId: 0,
  range: range,
  options: ModelDecorationOptions(
    description: 'test',
    inlineClassName: inlineClassName,
    inlineClassNameAffectsLetterSpacing: inlineClassNameAffectsLetterSpacing,
    beforeContentClassName: beforeContentClassName,
    afterContentClassName: afterContentClassName,
    affectsFont: affectsFont,
    isWholeLine: isWholeLine,
    hideInStringTokens: hideInStringTokens,
  ),
);

/// The decorations of the texts [injections] in a line that breaks at
/// [breakOffsets].
List<List<InlineDecoration>> _getInjectedDecorations(
  List<(int, InjectedTextOptions)> injections, {
  required List<int> breakOffsets,
  int wrappedTextIndentLength = 0,
  int baseViewLineNumber = 1,
}) => ModelLineProjectionData(
  injections: [
    for (final (offset, options) in injections) LineInjection(offset, options),
  ],
  breakOffsets: breakOffsets,
  breakOffsetsVisibleColumn: const [],
  wrappedTextIndentLength: wrappedTextIndentLength,
).getInlineDecorations(baseViewLineNumber);

void main() {
  group('InlineModelDecorationsComputer', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('no decorations', () {
      final result = _createComputer(
        'hello world',
        [],
      ).getDecorations(const Range(1, 1, 1, 12));
      expect(result.decorations, isEmpty);
      expect(result.inlineDecorations, [<InlineDecoration>[]]);
      expect(result.hasVariableFonts, [false]);
    });

    test('inline class name decoration on a single line', () {
      final result = _createComputer('hello world', [
        _createDecoration(
          'dec1',
          const Range(1, 1, 1, 6),
          inlineClassName: 'test-class',
        ),
      ]).getDecorations(const Range(1, 1, 1, 12));
      expect(result.decorations, hasLength(1));
      expect(result.inlineDecorations, const [
        [InlineDecoration(Range(1, 1, 1, 6), 'test-class', .regular)],
      ]);
      expect(result.hasVariableFonts, [false]);
    });

    test('inlineClassName with affectsLetterSpacing', () {
      final result = _createComputer('hello world', [
        _createDecoration(
          'dec1',
          const Range(1, 1, 1, 6),
          inlineClassName: 'test-class',
          inlineClassNameAffectsLetterSpacing: true,
        ),
      ]).getDecorations(const Range(1, 1, 1, 12));
      expect(result.inlineDecorations, const [
        [
          InlineDecoration(
            Range(1, 1, 1, 6),
            'test-class',
            .regularAffectingLetterSpacing,
          ),
        ],
      ]);
    });

    test('beforeContentClassName decoration', () {
      final result = _createComputer('hello world', [
        _createDecoration(
          'dec1',
          const Range(1, 3, 1, 8),
          beforeContentClassName: 'before-class',
        ),
      ]).getDecorations(const Range(1, 1, 1, 12));
      expect(result.inlineDecorations, const [
        [InlineDecoration(Range(1, 3, 1, 3), 'before-class', .before)],
      ]);
    });

    test('afterContentClassName decoration', () {
      final result = _createComputer('hello world', [
        _createDecoration(
          'dec1',
          const Range(1, 3, 1, 8),
          afterContentClassName: 'after-class',
        ),
      ]).getDecorations(const Range(1, 1, 1, 12));
      expect(result.inlineDecorations, const [
        [InlineDecoration(Range(1, 8, 1, 8), 'after-class', .after)],
      ]);
    });

    test('all decoration types combined', () {
      final result = _createComputer('hello world', [
        _createDecoration(
          'dec1',
          const Range(1, 2, 1, 6),
          inlineClassName: 'inline-class',
          beforeContentClassName: 'before-class',
          afterContentClassName: 'after-class',
        ),
      ]).getDecorations(const Range(1, 1, 1, 12));
      expect(result.inlineDecorations, const [
        [
          InlineDecoration(Range(1, 2, 1, 6), 'inline-class', .regular),
          InlineDecoration(Range(1, 2, 1, 2), 'before-class', .before),
          InlineDecoration(Range(1, 6, 1, 6), 'after-class', .after),
        ],
      ]);
    });

    test('decoration spanning multiple lines', () {
      final result = _createComputer('line one\nline two\nline three', [
        _createDecoration(
          'dec1',
          const Range(1, 3, 3, 5),
          inlineClassName: 'multi-line',
        ),
      ]).getDecorations(const Range(1, 1, 3, 11));
      const expected = InlineDecoration(
        Range(1, 3, 3, 5),
        'multi-line',
        .regular,
      );
      expect(result.inlineDecorations, const [
        [expected],
        [expected],
        [expected],
      ]);
    });

    test('decoration with affectsFont sets hasVariableFonts', () {
      final result = _createComputer('hello world', [
        _createDecoration(
          'dec1',
          const Range(1, 1, 1, 6),
          inlineClassName: 'font-class',
          affectsFont: true,
        ),
      ]).getDecorations(const Range(1, 1, 1, 12));
      expect(result.hasVariableFonts, [true]);
    });

    test('multiple decorations on different lines', () {
      final result = _createComputer('line one\nline two', [
        _createDecoration(
          'dec1',
          const Range(1, 1, 1, 5),
          inlineClassName: 'class-a',
        ),
        _createDecoration(
          'dec2',
          const Range(2, 1, 2, 5),
          inlineClassName: 'class-b',
        ),
      ]).getDecorations(const Range(1, 1, 2, 9));
      expect(result.inlineDecorations, const [
        [InlineDecoration(Range(1, 1, 1, 5), 'class-a', .regular)],
        [InlineDecoration(Range(2, 1, 2, 5), 'class-b', .regular)],
      ]);
    });

    test('decoration cache is used for same decoration id', () {
      final computer = _createComputer('hello world', [
        _createDecoration(
          'dec1',
          const Range(1, 1, 1, 6),
          inlineClassName: 'test-class',
        ),
      ]);
      final result1 = computer.getDecorations(const Range(1, 1, 1, 12));
      final result2 = computer.getDecorations(const Range(1, 1, 1, 12));
      expect(result1.decorations[0], same(result2.decorations[0]));
    });

    test('reset clears decoration cache', () {
      final computer = _createComputer('hello world', [
        _createDecoration(
          'dec1',
          const Range(1, 1, 1, 6),
          inlineClassName: 'test-class',
        ),
      ]);
      final result1 = computer.getDecorations(const Range(1, 1, 1, 12));
      computer.reset();
      final result2 = computer.getDecorations(const Range(1, 1, 1, 12));
      expect(result1.decorations[0], isNot(same(result2.decorations[0])));
    });

    test(
      'getInlineDecorations returns inline decorations for a model line',
      () {
        final computer = _createComputer('hello world', [
          _createDecoration(
            'dec1',
            const Range(1, 1, 1, 6),
            inlineClassName: 'test-class',
          ),
        ]);
        expect(computer.getInlineDecorations(1), const [
          [InlineDecoration(Range(1, 1, 1, 6), 'test-class', .regular)],
        ]);
      },
    );
  });

  group('InjectedTextInlineDecorationsComputer', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('no injections returns empty', () {
      expect(_getInjectedDecorations([], breakOffsets: [10]), isEmpty);
    });

    test('single injection with inlineClassName on a single output line', () {
      expect(
        _getInjectedDecorations(
          const [
            (5, .new(content: 'injected', inlineClassName: 'injected-class')),
          ],
          breakOffsets: [18], // 10 (original) + 8 (injected)
        ),
        const [
          [InlineDecoration(Range(1, 6, 1, 14), 'injected-class', .regular)],
        ],
      );
    });

    test(
      'injection without inlineClassName produces no inline decorations',
      () {
        expect(
          _getInjectedDecorations(
            const [(5, .new(content: 'injected'))],
            breakOffsets: [18],
          ),
          [<InlineDecoration>[]], // empty - no inlineClassName
        );
      },
    );

    test('fixed width injection uses its regular inline decoration', () {
      expect(
        _getInjectedDecorations(
          const [
            (
              5,
              .new(
                content: '\xa0',
                inlineClassName: 'fixed-width',
                widthInEm: 3,
              ),
            ),
          ],
          breakOffsets: [11],
        ),
        const [
          [InlineDecoration(Range(1, 6, 1, 7), 'fixed-width', .regular)],
        ],
      );
    });

    test('injection with inlineClassNameAffectsLetterSpacing', () {
      expect(
        _getInjectedDecorations(
          const [
            (
              0,
              .new(
                content: 'abc',
                inlineClassName: 'ls-class',
                inlineClassNameAffectsLetterSpacing: true,
              ),
            ),
          ],
          breakOffsets: [13], // 10 + 3
        ),
        const [
          [
            InlineDecoration(
              Range(1, 1, 1, 4),
              'ls-class',
              .regularAffectingLetterSpacing,
            ),
          ],
        ],
      );
    });

    test('multiple injections on a single output line', () {
      expect(
        _getInjectedDecorations(
          const [
            (2, .new(content: 'AA', inlineClassName: 'class-a')),
            (5, .new(content: 'BBB', inlineClassName: 'class-b')),
          ],
          breakOffsets: [15], // 10 + 2 + 3
        ),
        const [
          [
            InlineDecoration(Range(1, 3, 1, 5), 'class-a', .regular),
            InlineDecoration(Range(1, 8, 1, 11), 'class-b', .regular),
          ],
        ],
      );
    });

    test('injection spanning across wrapped lines', () {
      // Original text is 20 chars, injection of 10 chars at offset 8
      // Break offsets split at 15 and 30 (two wrapped lines)
      expect(
        _getInjectedDecorations(
          const [(8, .new(content: '1234567890', inlineClassName: 'injected'))],
          breakOffsets: [15, 30],
          baseViewLineNumber: 5,
        ),
        // Injected text starts at offset 8 in the input with injections
        // Line 0: [0, 15), injected text occupies [8, 18) -> clipped to [8, 15)
        // Line 1: [15, 30), injected text occupies [8, 18) -> clipped to
        // [15, 18) -> relative: [0, 3)
        const [
          [InlineDecoration(Range(5, 9, 5, 16), 'injected', .regular)],
          [InlineDecoration(Range(6, 1, 6, 4), 'injected', .regular)],
        ],
      );
    });

    test('injection with wrappedTextIndentLength on wrapped lines', () {
      expect(
        _getInjectedDecorations(
          const [
            (
              0,
              .new(
                content: '12345678901234567890',
                inlineClassName: 'injected',
              ),
            ),
          ],
          breakOffsets: [15, 30],
          wrappedTextIndentLength: 4,
        ),
        // Line 0 (outputLineIndex 0): no offset, start=0, end=15 -> columns 1
        // to 16
        // Line 1 (outputLineIndex 1): wrappedTextIndentLength=4, start=4+0=4,
        // end=4+5=9 -> columns 5 to 10
        const [
          [InlineDecoration(Range(1, 1, 1, 16), 'injected', .regular)],
          [InlineDecoration(Range(2, 5, 2, 10), 'injected', .regular)],
        ],
      );
    });

    test('injection starting in later wrapped line', () {
      // Injection at offset 20 which is past the first line break
      expect(
        _getInjectedDecorations(
          const [(20, .new(content: 'ab', inlineClassName: 'late-class'))],
          breakOffsets: [15, 32], // 30 + 2
        ),
        // Line 0: [0, 15) -> injection at offset 20 is past this line -> empty
        // Line 1: [15, 32) -> injection at offset 20 -> start=20-15=5,
        // end=22-15=7 -> columns 6 to 8
        const [
          <InlineDecoration>[],
          [InlineDecoration(Range(2, 6, 2, 8), 'late-class', .regular)],
        ],
      );
    });

    test('base view line number offsets correctly', () {
      expect(
        _getInjectedDecorations(
          const [(0, .new(content: 'test', inlineClassName: 'test-class'))],
          breakOffsets: [14],
          baseViewLineNumber: 10,
        ),
        const [
          [InlineDecoration(Range(10, 1, 10, 5), 'test-class', .regular)],
        ],
      );
    });

    test('range uses view line number, not model line number', () {
      // Upstream asks for the model line 3, which is the view line 7 (e.g. due
      // to previous lines wrapping). Here only the view line is known.
      expect(
        _getInjectedDecorations(
          const [(0, .new(content: 'ghost', inlineClassName: 'ghost-class'))],
          breakOffsets: [15], // 10 (original) + 5 (injected)
          baseViewLineNumber: 7,
        ),
        const [
          [InlineDecoration(Range(7, 1, 7, 6), 'ghost-class', .regular)],
        ],
      );
    });

    test(
      'range uses view line number on wrapped lines, not model line number',
      () {
        // Upstream asks for the model line 2, which wraps into the view lines 5
        // and 6. Here only the view lines are known.
        expect(
          _getInjectedDecorations(
            const [
              (0, .new(content: '1234567890', inlineClassName: 'wrap-class')),
            ],
            breakOffsets: [8, 20],
            baseViewLineNumber: 5,
          ),
          // First wrapped line uses view line 5, second uses view line 6
          const [
            [InlineDecoration(Range(5, 1, 5, 9), 'wrap-class', .regular)],
            [InlineDecoration(Range(6, 1, 6, 3), 'wrap-class', .regular)],
          ],
        );
      },
    );

    const spacer = InjectedTextOptions(
      content: '',
      inlineClassName: 'spacer',
      widthInEm: 1,
    );

    test('spacing-only injection in the middle of a line', () {
      expect(
        _getInjectedDecorations(const [(5, spacer)], breakOffsets: [10]),
        const [
          [InlineDecoration(Range(1, 6, 1, 6), 'spacer', .widthOnly)],
        ],
      );
    });

    test('spacing-only injection at the beginning of a line', () {
      expect(
        _getInjectedDecorations(const [(0, spacer)], breakOffsets: [10]),
        const [
          [InlineDecoration(Range(1, 1, 1, 1), 'spacer', .widthOnly)],
        ],
      );
    });

    test('spacing-only injection on an empty line', () {
      expect(
        _getInjectedDecorations(const [(0, spacer)], breakOffsets: [0]),
        const [
          [InlineDecoration(Range(1, 1, 1, 1), 'spacer', .widthOnly)],
        ],
      );
    });

    test(
      'spacing-only injection at a wrap boundary belongs to the following line',
      () {
        expect(
          _getInjectedDecorations(const [(5, spacer)], breakOffsets: [5, 10]),
          const [
            <InlineDecoration>[],
            [InlineDecoration(Range(2, 1, 2, 1), 'spacer', .widthOnly)],
          ],
        );
      },
    );

    test('spacing-only injection at the end of a line', () {
      // There is no following output line to move it to, so it stays at the end
      // of this one.
      expect(
        _getInjectedDecorations(const [(10, spacer)], breakOffsets: [10]),
        const [
          [InlineDecoration(Range(1, 11, 1, 11), 'spacer', .widthOnly)],
        ],
      );
    });

    test('spacing-only injection next to an injection with content', () {
      // The spacing-only injection must not shift the offsets of the injections
      // that follow it.
      expect(
        _getInjectedDecorations(
          const [
            (2, spacer),
            (5, .new(content: 'AB', inlineClassName: 'text-class')),
          ],
          breakOffsets: [12], // 10 (original) + 0 + 2
        ),
        const [
          [
            InlineDecoration(Range(1, 3, 1, 3), 'spacer', .widthOnly),
            InlineDecoration(Range(1, 6, 1, 8), 'text-class', .regular),
          ],
        ],
      );
    });

    test('spacing-only injection without inlineClassName produces no inline decorations', () {
      expect(
        _getInjectedDecorations(
          const [(5, .new(content: '', widthInEm: 1))],
          breakOffsets: [10],
        ),
        [<InlineDecoration>[]],
      );
    });
  });

  group('not in upstream', () {
    test('parts outside of the range are left out', () {
      final computer = _createComputer('a\nbcd\ne\nf', [
        _createDecoration(
          'dec1',
          const Range(1, 1, 4, 2),
          inlineClassName: 'inline',
          beforeContentClassName: 'before',
          afterContentClassName: 'after',
          affectsFont: true,
        ),
        _createDecoration(
          'dec2',
          const Range(2, 2, 3, 1),
          beforeContentClassName: 'before',
          affectsFont: true,
        ),
        _createDecoration(
          'dec3',
          const Range(1, 1, 3, 1),
          afterContentClassName: 'after',
          affectsFont: true,
        ),
      ]);
      const inline = InlineDecoration(Range(1, 1, 4, 2), 'inline', .regular);
      final result = computer.getDecorations(const Range(2, 1, 3, 2));
      expect(result.inlineDecorations, const [
        [inline, InlineDecoration(Range(2, 2, 2, 2), 'before', .before)],
        [inline, InlineDecoration(Range(3, 1, 3, 1), 'after', .after)],
      ]);
      expect(result.decorations, hasLength(3));
      expect(result.hasVariableFonts, [true, true]);
      expect(
        computer.getDecorations(const Range(1, 1, 4, 2)).hasVariableFonts,
        [true, true, true, true],
      );
    });

    test('before and after decorations can change the font alone', () {
      final computer = _createComputer('a\nb\nc', [
        _createDecoration(
          'dec1',
          const Range(1, 1, 3, 1),
          beforeContentClassName: 'before',
          afterContentClassName: 'after',
          affectsFont: true,
        ),
      ]);
      expect(
        computer.getDecorations(const Range(1, 1, 3, 2)).hasVariableFonts,
        [true, false, true],
      );
    });

    test('a decoration of whole lines covers them', () {
      final result = _createComputer('abc\ndefg', [
        _createDecoration('dec1', const Range(1, 2, 2, 3), isWholeLine: true),
      ]).getDecorations(const Range(1, 1, 2, 5));
      expect(result.decorations.single.range, const Range(1, 1, 2, 5));
    });

    test('injected text at the ends of a decoration', () {
      final model = createTextModel('abc\ndefg');
      addTearDown(model.dispose);
      final converter = _RecordingConverter(model);
      InlineModelDecorationsComputer(
        (viewRange, {required onlyMinimapDecorations}) => [
          _createDecoration('dec1', const Range(1, 2, 2, 3)),
          _createDecoration('dec2', const Range(1, 2, 2, 3), isWholeLine: true),
        ],
        model,
        converter,
      ).getDecorations(const Range(1, 1, 2, 5));
      // It is before a decoration of a part of a line, and inside of one of
      // whole lines.
      expect(converter.calls, const [
        (Range(1, 2, 2, 3), PositionAffinity.right),
        (Position(1, 1), PositionAffinity.left, true),
        (Position(2, 5), PositionAffinity.right, false),
      ]);
    });

    test('a decoration that is hidden in its tokens is left out', () {
      final support = TestTokenizationSupport(
        (line, state) => (
          tokens: [0, StandardTokenType.string.index << kTokenTypeOffset],
          endState: state,
        ),
      );
      addTearDown(tokenizationRegistry.register('test', support).dispose);
      final model = createTextModel('abc', languageId: 'test');
      addTearDown(model.dispose);
      model.tokenization.forceTokenization(1);
      final result = InlineModelDecorationsComputer(
        (viewRange, {required onlyMinimapDecorations}) => [
          for (final hide in [true, false])
            _createDecoration(
              '$hide',
              const Range(1, 1, 1, 3),
              inlineClassName: 'hidden $hide',
              hideInStringTokens: hide,
            ),
        ],
        model,
        IdentityCoordinatesConverter(model),
      ).getDecorations(const Range(1, 1, 1, 4));
      expect(result.decorations, hasLength(1));
      expect(result.inlineDecorations, const [
        [InlineDecoration(Range(1, 1, 1, 3), 'hidden false', .regular)],
      ]);
    });

    test('the decorations of the minimap are asked for on demand only', () {
      final reads = <bool>[];
      _createComputer(
          'a',
          [],
          onRead: ({required onlyMinimapDecorations}) =>
              reads.add(onlyMinimapDecorations),
        )
        ..getDecorations(const Range(1, 1, 1, 2))
        ..getDecorations(const Range(1, 1, 1, 2), onlyMinimapDecorations: true);
      expect(reads, [false, true]);
    });

    test(
      'injected text that ends at a wrap boundary is not in the next line',
      () {
        expect(
          _getInjectedDecorations(
            const [
              (2, .new(content: 'ab', inlineClassName: 'a')),
              (2, .new(content: '', inlineClassName: 'none')),
              (2, .new(content: 'cd', inlineClassName: 'c')),
            ],
            breakOffsets: [4, 8],
            wrappedTextIndentLength: 1,
          ),
          const [
            [InlineDecoration(Range(1, 3, 1, 5), 'a', .regular)],
            [InlineDecoration(Range(2, 2, 2, 4), 'c', .regular)],
          ],
        );
      },
    );
  });

  group('ViewDecorationsCollector', () {
    final options = ModelDecorationOptions(
      description: 'test',
      inlineClassName: 'a',
      affectsFont: true,
    );

    /// Lines [from] to [to] of a view in which each line has a decoration.
    ViewDecorationsCollector collect(
      int from,
      int to,
      KeptInlineDecorations kept,
    ) {
      final collector = ViewDecorationsCollector(Range(from, 1, to, 9), kept);
      for (var line = from; line <= to; line++) {
        collector.add(
          ViewModelDecoration(Range(line, 2, line, 4), options),
          options,
        );
      }
      return collector;
    }

    test('keeps the lines inside of the range', () {
      final kept = KeptInlineDecorations(10, 10);
      // Each range with the lines that it takes from those before
      final known = <int, List<InlineDecoration>>{};
      for (final (from, to, expected) in [
        (8, 17, <int>[]),
        (12, 21, [13, 14, 15, 16]),
        (14, 23, [15, 16, 17, 18, 19]),
        (9, 18, [10, 11, 12, 13, 14, 15, 16, 17]),
      ]) {
        final collector = collect(from, to, kept);
        final collection = collector.collection;
        expect(
          [
            for (var line = from; line <= to; line++)
              if (identical(
                collection.inlineDecorations[line - from],
                known[line],
              ))
                line,
          ],
          expected,
          reason: '$from to $to',
        );
        for (final (i, line) in collection.inlineDecorations.indexed) {
          expect(line.single.range, Range(from + i, 2, from + i, 4));
          // The first and the last line are not kept, nor those outside.
          if (i > 0 && from + i < to && from + i >= 10 && from + i < 20) {
            known[from + i] = line;
          }
        }
        expect(collection.hasVariableFonts, everyElement(isTrue));
        collector.keepLines(kept);
      }
    });

    test('tells whether a line has a decoration that was not kept', () {
      final kept = KeptInlineDecorations(1, 9);
      final collector = collect(1, 9, kept);
      expect(collector.hasInlineDecorations, isTrue);
      collector.keepLines(kept);
      final next = ViewDecorationsCollector(const Range(1, 1, 9, 9), kept);
      expect(next.collection.inlineDecorations[4], hasLength(1));
      next.add(ViewModelDecoration(const Range(5, 2, 5, 4), options), options);
      expect(next.collection.inlineDecorations[4], hasLength(1));
      expect(next.hasInlineDecorations, isFalse);
    });
  });
}
