// Upstream: src/vs/editor/test/common/viewLayout/lineDecorations.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/view_layout/line_decorations.dart';
import 'package:donaco/src/editor/common/view_layout/line_part.dart';
import 'package:donaco/src/editor/common/view_model/inline_decorations.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';

void main() {
  group('Editor ViewLayout - ViewLineParts', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    LineDecoration regular(int startColumn, int endColumn, String className) =>
        LineDecoration(startColumn, endColumn, className, .regular);
    DecorationSegment segment(int start, int end, String className) =>
        DecorationSegment(start, end, className, .none);

    test('Bug 9827:Overlapping inline decorations can cause wrong inline class to be applied', () {
      expect(
        normalizeLineDecorations('abcabcabcabcabcabcabcabcabcabc', [
          regular(1, 11, 'c1'),
          regular(3, 4, 'c2'),
        ]),
        [segment(0, 1, 'c1'), segment(2, 2, 'c2 c1'), segment(3, 9, 'c1')],
      );
    });

    test('issue #3462: no whitespace shown at the end of a decorated line', () {
      expect(
        normalizeLineDecorations('abcabcabcabcabcabcabcabcabcabc', [
          regular(15, 21, 'mtkw'),
          regular(20, 21, 'inline-folded'),
        ]),
        [segment(14, 18, 'mtkw'), segment(19, 19, 'mtkw inline-folded')],
      );
    });

    test('issue #3661: Link decoration bleeds to next line when wrapping', () {
      expect(
        LineDecoration.filter(
          const [
            InlineDecoration(Range(2, 12, 3, 30), 'detected-link', .regular),
          ],
          lineNumber: 3,
          minLineColumn: 12,
          maxLineColumn: 500,
        ),
        [regular(12, 30, 'detected-link')],
      );
    });

    test(
      'issue #37401: Allow both before and after decorations on empty line',
      () {
        expect(
          LineDecoration.filter(
            const [
              InlineDecoration(Range(4, 1, 4, 2), 'before', .before),
              InlineDecoration(Range(4, 0, 4, 1), 'after', .after),
            ],
            lineNumber: 4,
            minLineColumn: 1,
            maxLineColumn: 500,
          ),
          const [
            LineDecoration(1, 2, 'before', .before),
            LineDecoration(0, 1, 'after', .after),
          ],
        );
      },
    );

    test(
      'empty width only decorations are kept, empty regular ones are not',
      () {
        expect(
          LineDecoration.filter(
            const [
              InlineDecoration(Range(4, 3, 4, 3), 'spacer', .widthOnly),
              InlineDecoration(Range(4, 3, 4, 3), 'regular', .regular),
            ],
            lineNumber: 4,
            minLineColumn: 1,
            maxLineColumn: 500,
          ),
          const [LineDecoration(3, 3, 'spacer', .widthOnly)],
        );
      },
    );

    test('width only decorations come before other decorations at the same position', () {
      final decorations = [
        const LineDecoration(3, 3, 'regular', .regular),
        const LineDecoration(3, 3, 'after', .after),
        const LineDecoration(3, 3, 'spacer', .widthOnly),
        const LineDecoration(3, 3, 'before', .before),
      ]..sort();
      expect(decorations.map((d) => d.className), [
        'spacer',
        'before',
        'after',
        'regular',
      ]);
    });

    test('width only decorations are not turned into pseudo elements', () {
      expect(
        normalizeLineDecorations('abc', const [
          LineDecoration(2, 2, 'spacer', .widthOnly),
        ]),
        // The metadata has no flags: unlike a before or after decoration, this
        // is the injected content itself.
        [segment(1, 0, 'spacer')],
      );
    });

    test('ViewLineParts', () {
      void check(
        List<LineDecoration> decorations,
        List<DecorationSegment> expected,
      ) => expect(
        normalizeLineDecorations('abcabcabcabcabcabcabcabcabcabc', decorations),
        expected,
      );

      check(
        [regular(1, 2, 'c1'), regular(3, 4, 'c2')],
        [segment(0, 0, 'c1'), segment(2, 2, 'c2')],
      );
      check(
        [regular(1, 3, 'c1'), regular(3, 4, 'c2')],
        [segment(0, 1, 'c1'), segment(2, 2, 'c2')],
      );
      check(
        [regular(1, 4, 'c1'), regular(3, 4, 'c2')],
        [segment(0, 1, 'c1'), segment(2, 2, 'c1 c2')],
      );
      check(
        [regular(1, 4, 'c1'), regular(1, 4, 'c1*'), regular(3, 4, 'c2')],
        [segment(0, 1, 'c1 c1*'), segment(2, 2, 'c1 c1* c2')],
      );
      check(
        [
          regular(1, 4, 'c1'),
          regular(1, 4, 'c1*'),
          regular(1, 4, 'c1**'),
          regular(3, 4, 'c2'),
        ],
        [segment(0, 1, 'c1 c1* c1**'), segment(2, 2, 'c1 c1* c1** c2')],
      );
      check(
        [
          regular(1, 4, 'c1'),
          regular(1, 4, 'c1*'),
          regular(1, 4, 'c1**'),
          regular(3, 4, 'c2'),
          regular(3, 4, 'c2*'),
        ],
        [segment(0, 1, 'c1 c1* c1**'), segment(2, 2, 'c1 c1* c1** c2 c2*')],
      );
      check(
        [
          regular(1, 4, 'c1'),
          regular(1, 4, 'c1*'),
          regular(1, 4, 'c1**'),
          regular(3, 4, 'c2'),
          regular(3, 5, 'c2*'),
        ],
        [
          segment(0, 1, 'c1 c1* c1**'),
          segment(2, 2, 'c1 c1* c1** c2 c2*'),
          segment(3, 3, 'c2*'),
        ],
      );
    });
  });

  group('not in upstream', () {
    test('a border in the middle of a surrogate pair moves before it', () {
      expect(
        normalizeLineDecorations('a😀b', const [
          LineDecoration(1, 3, 'x', .regular),
          LineDecoration(3, 5, 'y', .regular),
        ]),
        const [
          DecorationSegment(0, 0, 'x', .none),
          DecorationSegment(1, 3, 'y', .none),
        ],
      );
    });

    test('a decoration may end behind the text', () {
      expect(
        normalizeLineDecorations('\ud83d', const [
          LineDecoration(1, 3, 'x', .regular),
        ]),
        const [DecorationSegment(0, 1, 'x', .none)],
      );
    });

    test('a segment has the flags of all its decorations', () {
      expect(
        normalizeLineDecorations('abcd', const [
          LineDecoration(1, 4, 'x', .before),
          LineDecoration(2, 3, 'y', .after),
          LineDecoration(3, 3, 'z', .regularAffectingLetterSpacing),
        ]),
        [
          const DecorationSegment(0, 0, 'x', .pseudoBefore),
          DecorationSegment(
            1,
            1,
            'y x',
            LinePartMetadata.pseudoBefore | LinePartMetadata.pseudoAfter,
          ),
          const DecorationSegment(2, 1, 'z x', .pseudoBefore),
          const DecorationSegment(2, 2, 'x', .pseudoBefore),
        ],
      );
    });

    test('of decorations with one end, the last to begin comes first', () {
      expect(
        normalizeLineDecorations('abcdef', const [
          LineDecoration(1, 6, 'x', .regular),
          LineDecoration(2, 4, 'y', .regular),
          LineDecoration(2, 4, 'z', .regular),
        ]),
        const [
          DecorationSegment(0, 0, 'x', .none),
          DecorationSegment(1, 2, 'z y x', .none),
          DecorationSegment(3, 4, 'x', .none),
        ],
      );
    });

    test('each decoration without characters has a segment of its own', () {
      expect(
        normalizeLineDecorations('abc', const [
          LineDecoration(1, 1, 'x', .before),
          LineDecoration(1, 1, 'y', .after),
        ]),
        const [
          DecorationSegment(0, -1, 'x', .pseudoBefore),
          DecorationSegment(0, -1, 'y', .pseudoAfter),
        ],
      );
    });

    test('extractWrapped cuts the decorations of a wrapped line', () {
      const decorations = [
        LineDecoration(1, 5, 'before', .regular),
        LineDecoration(3, 6, 'start', .before),
        LineDecoration(6, 8, 'inside', .regular),
        LineDecoration(8, 12, 'end', .after),
        LineDecoration(9, 12, 'after', .regular),
      ];
      expect(LineDecoration.extractWrapped(decorations, 4, 8), const [
        LineDecoration(1, 2, 'start', .before),
        LineDecoration(2, 4, 'inside', .regular),
        LineDecoration(4, 5, 'end', .after),
      ]);
      expect(LineDecoration.extractWrapped(const [], 4, 8), isEmpty);
    });

    test('compareTo looks at the columns, then the type, then the class', () {
      const decorations = [
        LineDecoration(1, 9, 'z', .regularAffectingLetterSpacing),
        LineDecoration(2, 3, 'z', .regularAffectingLetterSpacing),
        LineDecoration(2, 4, 'b', .regular),
        LineDecoration(2, 4, 'c', .regular),
        LineDecoration(2, 4, 'a', .regularAffectingLetterSpacing),
      ];
      expect(decorations.reversed.toList()..sort(), decorations);
      expect(decorations.first.compareTo(decorations.first), 0);
    });
  });
}
