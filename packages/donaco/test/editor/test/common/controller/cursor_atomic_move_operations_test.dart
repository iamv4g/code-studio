// Upstream: src/vs/editor/test/common/controller/cursorAtomicMoveOperations.test.ts

import 'package:donaco/src/editor/common/cursor/cursor_atomic_move_operations.dart';
import 'package:test/test.dart';

void main() {
  // As upstream, -1 stands for no result.
  group('Cursor move command test', () {
    test('Test whitespaceVisibleColumn', () {
      const testCases = [
        (
          lineContent: '        ',
          tabSize: 4,
          expectedPrevTabStopPosition: [-1, 0, 0, 0, 0, 4, 4, 4, 4, -1],
          expectedPrevTabStopVisibleColumn: [-1, 0, 0, 0, 0, 4, 4, 4, 4, -1],
          expectedVisibleColumn: [0, 1, 2, 3, 4, 5, 6, 7, 8, -1],
        ),
        (
          lineContent: '  ',
          tabSize: 4,
          expectedPrevTabStopPosition: [-1, 0, 0, -1],
          expectedPrevTabStopVisibleColumn: [-1, 0, 0, -1],
          expectedVisibleColumn: [0, 1, 2, -1],
        ),
        (
          lineContent: '\t',
          tabSize: 4,
          expectedPrevTabStopPosition: [-1, 0, -1],
          expectedPrevTabStopVisibleColumn: [-1, 0, -1],
          expectedVisibleColumn: [0, 4, -1],
        ),
        (
          lineContent: '\t ',
          tabSize: 4,
          expectedPrevTabStopPosition: [-1, 0, 1, -1],
          expectedPrevTabStopVisibleColumn: [-1, 0, 4, -1],
          expectedVisibleColumn: [0, 4, 5, -1],
        ),
        (
          lineContent: ' \t\t ',
          tabSize: 4,
          expectedPrevTabStopPosition: [-1, 0, 0, 2, 3, -1],
          expectedPrevTabStopVisibleColumn: [-1, 0, 0, 4, 8, -1],
          expectedVisibleColumn: [0, 1, 4, 8, 9, -1],
        ),
        (
          lineContent: ' \tA',
          tabSize: 4,
          expectedPrevTabStopPosition: [-1, 0, 0, -1, -1],
          expectedPrevTabStopVisibleColumn: [-1, 0, 0, -1, -1],
          expectedVisibleColumn: [0, 1, 4, -1, -1],
        ),
        (
          lineContent: 'A',
          tabSize: 4,
          expectedPrevTabStopPosition: [-1, -1, -1],
          expectedPrevTabStopVisibleColumn: [-1, -1, -1],
          expectedVisibleColumn: [0, -1, -1],
        ),
        (
          lineContent: '',
          tabSize: 4,
          expectedPrevTabStopPosition: [-1, -1],
          expectedPrevTabStopVisibleColumn: [-1, -1],
          expectedVisibleColumn: [0, -1],
        ),
      ];

      for (final testCase in testCases) {
        final maxPosition = testCase.expectedVisibleColumn.length;
        for (var position = 0; position < maxPosition; position++) {
          final actual = whitespaceVisibleColumn(
            testCase.lineContent,
            position,
            testCase.tabSize,
          );
          expect(
            [
              actual?.prevTabStopPosition ?? -1,
              actual?.prevTabStopVisibleColumn ?? -1,
              actual?.visibleColumn ?? -1,
            ],
            [
              testCase.expectedPrevTabStopPosition[position],
              testCase.expectedPrevTabStopVisibleColumn[position],
              testCase.expectedVisibleColumn[position],
            ],
          );
        }
      }
    });

    test('Test atomicPosition', () {
      const testCases = [
        (
          lineContent: '        ',
          tabSize: 4,
          expectedLeft: [-1, 0, 0, 0, 0, 4, 4, 4, 4, -1],
          expectedRight: [4, 4, 4, 4, 8, 8, 8, 8, -1, -1],
          expectedNearest: [0, 0, 0, 4, 4, 4, 4, 8, 8, -1],
        ),
        (
          lineContent: ' \t',
          tabSize: 4,
          expectedLeft: [-1, 0, 0, -1],
          expectedRight: [2, 2, -1, -1],
          expectedNearest: [0, 0, 2, -1],
        ),
        (
          lineContent: '\t ',
          tabSize: 4,
          expectedLeft: [-1, 0, -1, -1],
          expectedRight: [1, -1, -1, -1],
          expectedNearest: [0, 1, -1, -1],
        ),
        (
          lineContent: ' \t ',
          tabSize: 4,
          expectedLeft: [-1, 0, 0, -1, -1],
          expectedRight: [2, 2, -1, -1, -1],
          expectedNearest: [0, 0, 2, -1, -1],
        ),
        (
          lineContent: '        A',
          tabSize: 4,
          expectedLeft: [-1, 0, 0, 0, 0, 4, 4, 4, 4, -1, -1],
          expectedRight: [4, 4, 4, 4, 8, 8, 8, 8, -1, -1, -1],
          expectedNearest: [0, 0, 0, 4, 4, 4, 4, 8, 8, -1, -1],
        ),
        (
          lineContent: '      foo',
          tabSize: 4,
          expectedLeft: [-1, 0, 0, 0, 0, -1, -1, -1, -1, -1, -1],
          expectedRight: [4, 4, 4, 4, -1, -1, -1, -1, -1, -1, -1],
          expectedNearest: [0, 0, 0, 4, 4, -1, -1, -1, -1, -1, -1],
        ),
      ];

      for (final testCase in testCases) {
        for (final (direction, expected) in [
          (AtomicTabMoveDirection.left, testCase.expectedLeft),
          (AtomicTabMoveDirection.right, testCase.expectedRight),
          (AtomicTabMoveDirection.nearest, testCase.expectedNearest),
        ]) {
          final actual = [
            for (var i = 0; i < expected.length; i++)
              atomicTabPosition(
                    testCase.lineContent,
                    i,
                    testCase.tabSize,
                    direction,
                  ) ??
                  -1,
          ];
          expect(actual, expected);
        }
      }
    });
  });
}
