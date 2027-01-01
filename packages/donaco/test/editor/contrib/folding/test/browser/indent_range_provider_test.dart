// Upstream: src/vs/editor/contrib/folding/test/browser/indentRangeProvider.test.ts
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/contrib/folding/browser/indent_range_provider.dart';
import 'package:test/test.dart';

import '../../../../test/common/test_text_model.dart';

typedef ExpectedRange = ({
  int startLineNumber,
  int endLineNumber,
  int parentIndex,
});

void assertRanges(
  List<String> lines,
  List<ExpectedRange> expected, {
  required bool offSide,
  FoldingMarkers? markers,
}) {
  final model = createTextModel(lines.join('\n'));
  final actual = computeRanges(model, offSide: offSide, markers: markers);
  expect([
    for (var i = 0; i < actual.length; i++)
      r(
        actual.getStartLineNumber(i),
        actual.getEndLineNumber(i),
        actual.getParentIndex(i),
      ),
  ], expected);
  model.dispose();
}

ExpectedRange r(int startLineNumber, int endLineNumber, int parentIndex) => (
  startLineNumber: startLineNumber,
  endLineNumber: endLineNumber,
  parentIndex: parentIndex,
);

void main() {
  group('Indentation Folding', () {
    test('Fold one level', () {
      const range = ['A', '  A', '  A', '  A'];
      assertRanges(range, [r(1, 4, -1)], offSide: true);
      assertRanges(range, [r(1, 4, -1)], offSide: false);
    });

    test('Fold two levels', () {
      const range = ['A', '  A', '  A', '    A', '    A'];
      assertRanges(range, [r(1, 5, -1), r(3, 5, 0)], offSide: true);
      assertRanges(range, [r(1, 5, -1), r(3, 5, 0)], offSide: false);
    });

    test('Fold three levels', () {
      const range = ['A', '  A', '    A', '      A', 'A'];
      assertRanges(range, [r(1, 4, -1), r(2, 4, 0), r(3, 4, 1)], offSide: true);
      assertRanges(range, [
        r(1, 4, -1),
        r(2, 4, 0),
        r(3, 4, 1),
      ], offSide: false);
    });

    test('Fold decreasing indent', () {
      const range = ['    A', '  A', 'A'];
      assertRanges(range, [], offSide: true);
      assertRanges(range, [], offSide: false);
    });

    test('Fold Java', () {
      assertRanges(
        [
          /* 1*/ 'class A {',
          /* 2*/ '  void foo() {',
          /* 3*/ '    console.log();',
          /* 4*/ '    console.log();',
          /* 5*/ '  }',
          /* 6*/ '',
          /* 7*/ '  void bar() {',
          /* 8*/ '    console.log();',
          /* 9*/ '  }',
          /*10*/ '}',
          /*11*/ 'interface B {',
          /*12*/ '  void bar();',
          /*13*/ '}',
        ],
        [r(1, 9, -1), r(2, 4, 0), r(7, 8, 0), r(11, 12, -1)],
        offSide: false,
      );
    });

    test('Fold Javadoc', () {
      assertRanges(
        [
          /* 1*/ '/**',
          /* 2*/ ' * Comment',
          /* 3*/ ' */',
          /* 4*/ 'class A {',
          /* 5*/ '  void foo() {',
          /* 6*/ '  }',
          /* 7*/ '}',
        ],
        [r(1, 3, -1), r(4, 6, -1)],
        offSide: false,
      );
    });
    test('Fold Whitespace Java', () {
      assertRanges(
        [
          /* 1*/ 'class A {',
          /* 2*/ '',
          /* 3*/ '  void foo() {',
          /* 4*/ '     ',
          /* 5*/ '     return 0;',
          /* 6*/ '  }',
          /* 7*/ '      ',
          /* 8*/ '}',
        ],
        [r(1, 7, -1), r(3, 5, 0)],
        offSide: false,
      );
    });

    test('Fold Whitespace Python', () {
      assertRanges(
        [
          /* 1*/ 'def a:',
          /* 2*/ '  pass',
          /* 3*/ '   ',
          /* 4*/ '  def b:',
          /* 5*/ '    pass',
          /* 6*/ '  ',
          /* 7*/ '      ',
          /* 8*/ 'def c: # since there was a deintent here',
        ],
        [r(1, 5, -1), r(4, 5, 0)],
        offSide: true,
      );
    });

    test('Fold Tabs', () {
      assertRanges(
        [
          /* 1*/ 'class A {',
          /* 2*/ '\t\t',
          /* 3*/ '\tvoid foo() {',
          /* 4*/ '\t \t//hello',
          /* 5*/ '\t    return 0;',
          /* 6*/ '  \t}',
          /* 7*/ '      ',
          /* 8*/ '}',
        ],
        [r(1, 7, -1), r(3, 5, 0)],
        offSide: false,
      );
    });
  });

  final markers = FoldingMarkers(
    start: RegExp(r'^\s*#region\b'),
    end: RegExp(r'^\s*#endregion\b'),
  );

  group('Folding with regions', () {
    test('Inside region, indented', () {
      assertRanges(
        [
          /* 1*/ 'class A {',
          /* 2*/ '  #region',
          /* 3*/ '  void foo() {',
          /* 4*/ '     ',
          /* 5*/ '     return 0;',
          /* 6*/ '  }',
          /* 7*/ '  #endregion',
          /* 8*/ '}',
        ],
        [r(1, 7, -1), r(2, 7, 0), r(3, 5, 1)],
        offSide: false,
        markers: markers,
      );
    });
    test('Inside region, not indented', () {
      assertRanges(
        [
          /* 1*/ 'var x;',
          /* 2*/ '#region',
          /* 3*/ 'void foo() {',
          /* 4*/ '     ',
          /* 5*/ '     return 0;',
          /* 6*/ '  }',
          /* 7*/ '#endregion',
          /* 8*/ '',
        ],
        [r(2, 7, -1), r(3, 6, 0)],
        offSide: false,
        markers: markers,
      );
    });
    test('Empty Regions', () {
      assertRanges(
        [
          /* 1*/ 'var x;',
          /* 2*/ '#region',
          /* 3*/ '#endregion',
          /* 4*/ '#region',
          /* 5*/ '',
          /* 6*/ '#endregion',
          /* 7*/ 'var y;',
        ],
        [r(2, 3, -1), r(4, 6, -1)],
        offSide: false,
        markers: markers,
      );
    });
    test('Nested Regions', () {
      assertRanges(
        [
          /* 1*/ 'var x;',
          /* 2*/ '#region',
          /* 3*/ '#region',
          /* 4*/ '',
          /* 5*/ '#endregion',
          /* 6*/ '#endregion',
          /* 7*/ 'var y;',
        ],
        [r(2, 6, -1), r(3, 5, 0)],
        offSide: false,
        markers: markers,
      );
    });
    test('Nested Regions 2', () {
      assertRanges(
        [
          /* 1*/ 'class A {',
          /* 2*/ '  #region',
          /* 3*/ '',
          /* 4*/ '  #region',
          /* 5*/ '',
          /* 6*/ '  #endregion',
          /* 7*/ '  // comment',
          /* 8*/ '  #endregion',
          /* 9*/ '}',
        ],
        [r(1, 8, -1), r(2, 8, 0), r(4, 6, 1)],
        offSide: false,
        markers: markers,
      );
    });
    test('Incomplete Regions', () {
      assertRanges(
        [
          /* 1*/ 'class A {',
          /* 2*/ '#region',
          /* 3*/ '  // comment',
          /* 4*/ '}',
        ],
        [r(2, 3, -1)],
        offSide: false,
        markers: markers,
      );
    });
    test('Incomplete Regions 2', () {
      assertRanges(
        [
          /* 1*/ '',
          /* 2*/ '#region',
          /* 3*/ '#region',
          /* 4*/ '#region',
          /* 5*/ '  // comment',
          /* 6*/ '#endregion',
          /* 7*/ '#endregion',
          /* 8*/ ' // hello',
        ],
        [r(3, 7, -1), r(4, 6, 0)],
        offSide: false,
        markers: markers,
      );
    });
    test('Indented region before', () {
      assertRanges(
        [
          /* 1*/ 'if (x)',
          /* 2*/ '  return;',
          /* 3*/ '',
          /* 4*/ '#region',
          /* 5*/ '  // comment',
          /* 6*/ '#endregion',
        ],
        [r(1, 3, -1), r(4, 6, -1)],
        offSide: false,
        markers: markers,
      );
    });
    test('Indented region before 2', () {
      assertRanges(
        [
          /* 1*/ 'if (x)',
          /* 2*/ '  log();',
          /* 3*/ '',
          /* 4*/ '    #region',
          /* 5*/ '      // comment',
          /* 6*/ '    #endregion',
        ],
        [r(1, 6, -1), r(2, 6, 0), r(4, 6, 1)],
        offSide: false,
        markers: markers,
      );
    });
    test('Indented region in-between', () {
      assertRanges(
        [
          /* 1*/ '#region',
          /* 2*/ '  // comment',
          /* 3*/ '  if (x)',
          /* 4*/ '    return;',
          /* 5*/ '',
          /* 6*/ '#endregion',
        ],
        [r(1, 6, -1), r(3, 5, 0)],
        offSide: false,
        markers: markers,
      );
    });
    test('Indented region after', () {
      assertRanges(
        [
          /* 1*/ '#region',
          /* 2*/ '  // comment',
          /* 3*/ '',
          /* 4*/ '#endregion',
          /* 5*/ '  if (x)',
          /* 6*/ '    return;',
        ],
        [r(1, 4, -1), r(5, 6, -1)],
        offSide: false,
        markers: markers,
      );
    });
    test('With off-side', () {
      assertRanges(
        [
          /* 1*/ '#region',
          /* 2*/ '  ',
          /* 3*/ '',
          /* 4*/ '#endregion',
          /* 5*/ '',
        ],
        [r(1, 4, -1)],
        offSide: true,
        markers: markers,
      );
    });
    test('Nested with off-side', () {
      assertRanges(
        [
          /* 1*/ '#region',
          /* 2*/ '  ',
          /* 3*/ '#region',
          /* 4*/ '',
          /* 5*/ '#endregion',
          /* 6*/ '',
          /* 7*/ '#endregion',
          /* 8*/ '',
        ],
        [r(1, 7, -1), r(3, 5, 0)],
        offSide: true,
        markers: markers,
      );
    });
    test('Issue 35981', () {
      assertRanges(
        [
          /* 1*/ 'function thisFoldsToEndOfPage() {',
          /* 2*/ '  const variable = []',
          /* 3*/ '    // #region',
          /* 4*/ '    .reduce((a, b) => a,[]);',
          /* 5*/ '}',
          /* 6*/ '',
          /* 7*/ 'function thisFoldsProperly() {',
          /* 8*/ '  const foo = "bar"',
          /* 9*/ '}',
        ],
        [r(1, 4, -1), r(2, 4, 0), r(7, 8, -1)],
        offSide: false,
        markers: markers,
      );
    });
    test('Misspelled Markers', () {
      assertRanges(
        [
          /* 1*/ '#Region',
          /* 2*/ '#endregion',
          /* 3*/ '#regionsandmore',
          /* 4*/ '#endregion',
          /* 5*/ '#region',
          /* 6*/ '#end region',
          /* 7*/ '#region',
          /* 8*/ '#endregionff',
        ],
        [],
        offSide: true,
        markers: markers,
      );
    });
    test('Issue 79359', () {
      assertRanges(
        [
          /* 1*/ '#region',
          /* 2*/ '',
          /* 3*/ 'class A',
          /* 4*/ '  foo',
          /* 5*/ '',
          /* 6*/ 'class A',
          /* 7*/ '  foo',
          /* 8*/ '',
          /* 9*/ '#endregion',
        ],
        [r(1, 9, -1), r(3, 4, 0), r(6, 7, 0)],
        offSide: true,
        markers: markers,
      );
    });
    test('Markers with stateful flags', () {
      assertRanges(
        [/* 1*/ '#region', /* 2*/ 'content', /* 3*/ '#endregion'],
        [r(1, 3, -1)],
        offSide: false,
        markers: FoldingMarkers(
          start: RegExp(r'^\s*#region\b'),
          end: RegExp(r'^\s*#endregion\b'),
        ),
      );

      assertRanges(
        [/* 1*/ '#REGION', /* 2*/ 'content', /* 3*/ '#endregion'],
        [r(1, 3, -1)],
        offSide: false,
        markers: FoldingMarkers(
          start: RegExp(r'^\s*#region\b', caseSensitive: false),
          end: RegExp(r'^\s*#endregion\b'),
        ),
      );

      assertRanges(
        [/* 1*/ '#REGION', /* 2*/ 'content', /* 3*/ '#ENDREGION'],
        [],
        offSide: false,
        markers: FoldingMarkers(
          start: RegExp(r'^\s*#region\b', caseSensitive: false),
          end: RegExp(r'^\s*#endregion\b'),
        ),
      );

      assertRanges(
        [/* 1*/ '#REGION', /* 2*/ 'content', /* 3*/ '#ENDREGION'],
        [],
        offSide: false,
        markers: FoldingMarkers(
          start: RegExp(r'^\s*#region\b'),
          end: RegExp(r'^\s*#endregion\b', caseSensitive: false),
        ),
      );
    });
  });
}
