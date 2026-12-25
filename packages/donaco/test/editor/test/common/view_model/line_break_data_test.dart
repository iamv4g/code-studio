// Upstream: src/vs/editor/test/common/viewModel/lineBreakData.test.ts
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model_line_projection_data.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';

List<int> _sequence(int length) => [for (var i = 0; i < length; i++) i];

ModelLineProjectionData _createData(
  List<(int, String)> injections,
  List<int> breakOffsets,
  int wrappedTextIndentLength, {
  InjectedTextCursorStops cursorStops = .both,
}) => ModelLineProjectionData(
  injections: [
    for (final (offset, content) in injections)
      LineInjection(
        offset,
        InjectedTextOptions(content: content, cursorStops: cursorStops),
      ),
  ],
  breakOffsets: breakOffsets,
  breakOffsetsVisibleColumn: const [],
  wrappedTextIndentLength: wrappedTextIndentLength,
);

void _testInverse(ModelLineProjectionData data) {
  for (var i = 0; i < 100; i++) {
    final OutputPosition(:outputLineIndex, :outputOffset) = data
        .translateToOutputPosition(i);
    expect(data.translateToInputOffset(outputLineIndex, outputOffset), i);
  }
}

List<int> _getInputOffsets(ModelLineProjectionData data, int outputLineIndex) =>
    [
      for (final i in _sequence(20))
        data.translateToInputOffset(outputLineIndex, i),
    ];

List<String> _getOutputOffsets(
  ModelLineProjectionData data,
  PositionAffinity affinity,
) => [
  for (final i in _sequence(25))
    '${data.translateToOutputPosition(i, affinity)}',
];

/// The texts from `[line]:[from]` to `[line]:[to]`.
List<String> _run(int line, int from, int to) => [
  for (var i = from; i <= to; i++) '$line:$i',
];

void main() {
  group('Editor ViewModel - LineBreakData', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('Basic', () {
      const data = ModelLineProjectionData(
        breakOffsets: [100],
        breakOffsetsVisibleColumn: [0],
        wrappedTextIndentLength: 10,
      );
      expect(data.translateToInputOffset(0, 50), 50);
      expect(data.translateToInputOffset(1, 60), 150);
    });

    group('Injected Text 1', () {
      final data = _createData(
        [(2, '1'), (3, '22'), (10, '333')],
        [10, 100],
        10,
      );

      test('getInputOffsetOfOutputPosition', () {
        // For every view model position, what is the model position?
        expect(_getInputOffsets(data, 0), [
          ...[0, 1, 2, 2, 3, 3, 3, 4, 5, 6, 7, 8, 9, 10, 10, 10, 10, 11, 12],
          13,
        ]);
        expect(_getInputOffsets(data, 1), [
          ...[7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 8, 9, 10, 10, 10, 10, 11, 12],
          13,
        ]);
      });

      test('getOutputPositionOfInputOffset', () {
        data.translateToOutputPosition(20);
        expect(_getOutputOffsets(data, .none), [
          ...['0:0', '0:1', '0:2', '0:4', '0:7', '0:8', '0:9'],
          ..._run(1, 10, 13),
          ..._run(1, 17, 30),
        ]);
        expect(_getOutputOffsets(data, .left), [
          ...['0:0', '0:1', '0:2', '0:4', '0:7', '0:8', '0:9', '0:10'],
          ..._run(1, 11, 13),
          ..._run(1, 17, 30),
        ]);
        expect(_getOutputOffsets(data, .right), [
          ...['0:0', '0:1', '0:3', '0:6', '0:7', '0:8', '0:9'],
          ..._run(1, 10, 12),
          ..._run(1, 16, 30),
        ]);
      });

      test(
        'getInputOffsetOfOutputPosition is inverse of getOutputPositionOfInputOffset',
        () => _testInverse(data),
      );

      test('normalization', () {
        expect(
          [
            for (final i in _sequence(25))
              '${data.normalizeOutputPosition(1, i, .right)}',
          ],
          [
            ..._run(1, 0, 12),
            ...['1:16', '1:16', '1:16', '1:16'],
            ..._run(1, 17, 24),
          ],
        );
      });
    });

    group('Injected Text 2', () {
      final data = _createData([(2, '1'), (2, '22'), (6, '333')], [10, 100], 0);

      test('getInputOffsetOfOutputPosition', () {
        expect(_getInputOffsets(data, 0), [
          ...[0, 1, 2, 2, 2, 2, 3, 4, 5, 6, 6, 6, 6, 7, 8, 9, 10, 11, 12, 13],
        ]);
        expect(_getInputOffsets(data, 1), [
          ...[6, 6, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20],
          ...[21, 22, 23],
        ]);
      });

      test(
        'getInputOffsetOfOutputPosition is inverse of getOutputPositionOfInputOffset',
        () => _testInverse(data),
      );
    });

    group('Injected Text 3', () {
      final data = _createData([(2, '1'), (2, '22'), (7, '333')], [10, 100], 0);

      test('getInputOffsetOfOutputPosition', () {
        expect(_getInputOffsets(data, 0), [
          ...[0, 1, 2, 2, 2, 2, 3, 4, 5, 6, 7, 7, 7, 7, 8, 9, 10, 11, 12, 13],
        ]);
        expect(_getInputOffsets(data, 1), [
          ...[7, 7, 7, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20],
          ...[21, 22, 23],
        ]);
      });

      test(
        'getInputOffsetOfOutputPosition is inverse of getOutputPositionOfInputOffset',
        () => _testInverse(data),
      );
    });
  });

  group('not in upstream', () {
    test('the end of a line and the start of the next are one place', () {
      final data = _createData([], [5, 9, 12], 2);
      OutputPosition normalize(
        int line,
        int offset,
        PositionAffinity affinity,
      ) => data.normalizeOutputPosition(line, offset, affinity);
      expect(normalize(0, 5, .right), const OutputPosition(1, 2));
      expect(normalize(0, 4, .right), const OutputPosition(0, 4));
      expect(normalize(1, 2, .left), const OutputPosition(0, 5));
      expect(normalize(1, 3, .left), const OutputPosition(1, 3));
      // There is nothing before the first line and after the last one.
      expect(normalize(0, 0, .left), const OutputPosition(0, 0));
      expect(normalize(0, 2, .left), const OutputPosition(0, 2));
      expect(normalize(2, 5, .right), const OutputPosition(2, 5));
      expect(normalize(0, 5, .none), const OutputPosition(0, 5));
      expect(normalize(1, 2, .none), const OutputPosition(1, 2));
    });

    test('the lines have their indentation in their length', () {
      final data = _createData([], [5, 9, 12], 2);
      expect(data.outputLineCount, 3);
      expect([0, 1, 2].map(data.getMinOutputOffset), [0, 2, 2]);
      expect([0, 1, 2].map(data.getMaxOutputOffset), [5, 6, 5]);
      expect(
        data.translateToOutputPosition(9, .left),
        const OutputPosition(1, 6),
      );
      expect(const OutputPosition(1, 6).toPosition(10).toString(), '(11,7)');
    });

    test('a place inside of touching injected texts moves out of all', () {
      const contents = [(2, 'ab'), (2, 'cd'), (2, 'ef'), (4, 'g')];
      List<int> offsets(
        PositionAffinity affinity,
        InjectedTextCursorStops cursorStops,
      ) {
        final data = _createData(contents, [20], 0, cursorStops: cursorStops);
        return [
          for (final i in _sequence(12))
            data.normalizeOutputPosition(0, i, affinity).outputOffset,
        ];
      }

      for (final PositionAffinity affinity in [.left, .leftOfInjectedText]) {
        expect(offsets(affinity, .both), [
          0,
          1,
          2,
          2,
          2,
          2,
          2,
          2,
          2,
          9,
          10,
          10,
        ]);
      }
      for (final PositionAffinity affinity in [.right, .rightOfInjectedText]) {
        expect(offsets(affinity, .both), [
          0,
          1,
          8,
          8,
          8,
          8,
          8,
          8,
          8,
          9,
          11,
          11,
        ]);
      }
      expect(offsets(.none, .both), [0, 1, 2, 2, 4, 4, 6, 6, 8, 9, 10, 11]);
      expect(offsets(.none, .left), [0, 1, 2, 2, 2, 4, 4, 6, 6, 9, 10, 10]);
      expect(offsets(.none, .right), [0, 1, 2, 2, 4, 4, 6, 6, 8, 9, 10, 11]);
      expect(offsets(.none, .none), [0, 1, 2, 2, 2, 2, 2, 2, 2, 9, 10, 10]);
    });

    test('getInjectedText finds the text at a place', () {
      final data = _createData([(2, 'ab'), (2, 'cd'), (9, 'e')], [5, 20], 3);
      List<String?> contents(int line) => [
        for (final i in _sequence(13)) data.getInjectedText(line, i)?.content,
      ];
      expect(contents(0), [
        ...[null, null, 'ab', 'ab', 'ab', 'cd', 'cd'],
        ...List.filled(6, null),
      ]);
      expect(contents(1), [
        ...['cd', 'cd', 'cd', 'cd', 'cd'],
        ...List.filled(6, null),
        ...['e', 'e'],
      ]);
    });
  });
}
