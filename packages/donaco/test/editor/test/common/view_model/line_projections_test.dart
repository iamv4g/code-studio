import 'dart:math' as math;

import 'package:donaco/src/editor/common/model_line_projection_data.dart';
import 'package:donaco/src/editor/common/view_model/line_projections.dart';
import 'package:donaco/src/editor/common/view_model/model_line_projection.dart';
import 'package:test/test.dart';

/// A line that has [viewLineCount] lines in the view while it is visible.
ModelLineProjection _line(int viewLineCount, {bool isVisible = true}) =>
    .create(
      ModelLineProjectionData(
        breakOffsets: [for (var i = 1; i <= viewLineCount; i++) i],
        breakOffsetsVisibleColumn: [
          for (var i = 1; i <= viewLineCount; i++) i.toDouble(),
        ],
        wrappedTextIndentLength: 0,
      ),
      isVisible: isVisible,
    );

/// Compares [lines] with a plain list of the same lines, at [probes] or
/// everywhere.
void _check(
  LineProjections lines,
  List<ModelLineProjection> expected, [
  Iterable<int>? probes,
]) {
  expect(lines.length, expected.length);
  final places = <ViewLineInfo>[];
  final before = <int>[];
  for (final (i, line) in expected.indexed) {
    before.add(places.length);
    for (var j = 0; j < line.viewLineCount; j++) {
      places.add((lineNumber: i + 1, outputLineIndex: j));
    }
  }
  expect(lines.viewLineCount, places.length);
  expect(
    [
      for (final (:from, :to) in lines.hiddenLines) ...[from, to],
    ],
    [
      for (final (i, line) in expected.indexed)
        if (!line.isVisible) ...[
          if (i == 0 || expected[i - 1].isVisible) i + 1,
          if (i + 1 == expected.length || expected[i + 1].isVisible) i + 1,
        ],
    ],
  );
  expect(lines.areHidden(lines.hiddenLines), isTrue);

  final all = Iterable.generate(expected.length, (i) => i + 1);
  for (final line in probes ?? all) {
    expect(lines[line], same(expected[line - 1]), reason: 'line $line');
    expect(lines.getViewLineCountBefore(line), before[line - 1]);
    final found = lines.find(line);
    expect(found.line, same(expected[line - 1]));
    expect(found.viewLinesBefore, before[line - 1]);
    final above = expected.lastIndexWhere((line) => line.isVisible, line - 1);
    expect(lines.findVisibleUpwards(line), above == -1 ? null : above + 1);
    for (final isVisible in [true, false]) {
      final below = expected.indexWhere(
        (line) => line.isVisible == isVisible,
        line - 1,
      );
      expect(
        lines.findDownwards(line, isVisible: isVisible),
        below == -1 ? null : below + 1,
      );
    }
  }
  final step = probes == null ? 1 : math.max(1, places.length ~/ 40);
  for (var i = 0; i < places.length; i += step) {
    expect(lines.getViewLineInfo(i + 1), places[i], reason: 'view line $i');
  }
}

void main() {
  test('gives each line its number', () {
    for (final length in [0, 1, 255, 256, 257, 700]) {
      final expected = [for (var i = 1; i <= length; i++) _line(1 + i % 3)];
      final asked = <int>[];
      final lines = LineProjections(length, (lineNumber) {
        asked.add(lineNumber);
        return expected[lineNumber - 1];
      });
      expect(asked, [for (var i = 1; i <= length; i++) i]);
      _check(lines, expected);
    }
  });

  test('finds nothing behind the last line', () {
    final lines = LineProjections(3, (_) => _line(1));
    expect(lines.findDownwards(4, isVisible: true), isNull);
    expect(lines.findDownwards(4, isVisible: false), isNull);
  });

  test('rejects lines that do not exist', () {
    final lines = LineProjections(3, (_) => _line(1));
    for (final line in [0, 4]) {
      expect(() => lines[line], throwsRangeError);
      expect(() => lines[line] = _line(1), throwsRangeError);
    }
    expect(() => lines.insertAll(0, [_line(1)]), throwsRangeError);
    expect(() => lines.insertAll(5, [_line(1)]), throwsRangeError);
    expect(() => lines.insertAll(5, []), throwsRangeError);
    expect(() => lines.removeRange(1, 4), throwsRangeError);
    // Nothing
    for (final line in [1, 2, 4]) {
      lines.removeRange(line, line - 1);
    }
    _check(lines, [for (var i = 1; i <= 3; i++) lines[i]]);
  });

  test('hides whole blocks and parts of them', () {
    for (final ranges in <List<({int from, int to})>>[
      [],
      [(from: 1, to: 900)],
      [(from: 1, to: 256)],
      [(from: 257, to: 512)],
      [(from: 256, to: 257)],
      [(from: 2, to: 899)],
      [(from: 1, to: 1), (from: 3, to: 3), (from: 900, to: 900)],
      [(from: 10, to: 300), (from: 302, to: 302), (from: 500, to: 513)],
    ]) {
      final expected = [for (var i = 1; i <= 900; i++) _line(1 + i % 3)];
      final lines = LineProjections(900, (line) => expected[line - 1]);
      bool isHidden(int line) =>
          ranges.any((range) => range.from <= line && line <= range.to);

      lines.setHidden(ranges);
      final hidden = [for (var i = 1; i <= 900; i++) lines[i]];
      for (final (i, line) in hidden.indexed) {
        expect(line.isVisible, !isHidden(i + 1), reason: '$ranges, line $i');
        expect(line.projectionData, same(expected[i].projectionData));
      }
      _check(lines, hidden);

      // The same once more leaves the lines alone.
      lines.setHidden(ranges);
      _check(lines, hidden);

      lines.setHidden(const []);
      expect([
        for (var i = 1; i <= 900; i++) lines[i].isVisible,
      ], everyElement(true));
      _check(lines, [for (var i = 1; i <= 900; i++) lines[i]]);
    }
  });

  test('knows whether just these lines are hidden', () {
    final lines = LineProjections(1000, (_) => _line(1))
      ..setHidden([
        (from: 5, to: 5),
        (from: 200, to: 600),
        (from: 999, to: 1000),
      ]);
    bool areHidden(List<(int, int)> ranges) => lines.areHidden([
      for (final (from, to) in ranges) (from: from, to: to),
    ]);

    expect(areHidden([(5, 5), (200, 600), (999, 1000)]), isTrue);
    expect(areHidden([(5, 5), (200, 600)]), isFalse);
    expect(areHidden([(200, 600), (999, 1000)]), isFalse);
    expect(areHidden([(5, 5), (200, 599), (999, 1000)]), isFalse);
    expect(areHidden([(5, 5), (199, 600), (999, 1000)]), isFalse);
    // As many lines, but others
    expect(areHidden([(6, 6), (200, 600), (999, 1000)]), isFalse);
    expect(areHidden([(5, 5), (201, 601), (999, 1000)]), isFalse);
    expect(areHidden([(5, 5), (200, 600), (1000, 1001)]), isFalse);
    expect(areHidden([]), isFalse);
    lines.setHidden([]);
    expect(areHidden([]), isTrue);
  });

  test('a new line keeps the numbers of the others right', () {
    final expected = [for (var i = 1; i <= 600; i++) _line(1)];
    final lines = LineProjections(600, (line) => expected[line - 1]);
    for (final (line, projection) in [
      (1, _line(3)),
      (1, _line(2)),
      (256, _line(2)),
      (257, _line(2)),
      (600, _line(4)),
      (300, _line(5, isVisible: false)),
      // As many lines in the view as before
      (300, _line(2, isVisible: false)),
      (2, _line(1)),
    ]) {
      lines[line] = expected[line - 1] = projection;
      _check(lines, expected, [1, 2, 255, 256, 257, 299, 300, 301, 600]);
    }
    _check(lines, expected);
  });

  test('adds lines at the border of two blocks', () {
    for (final (line, lengths) in [
      // Before all, and behind the only line of the first block
      (1, [3, 256, 88]),
      (2, [3, 256, 88]),
      (3, [1, 258, 88]),
      // Behind the last line of the second block, not before the third
      (257, [1, 258, 88]),
      (258, [1, 258, 88]),
      (259, [1, 256, 90]),
    ]) {
      final expected = [for (var i = 1; i <= 600; i++) _line(1 + i % 3)];
      final lines = LineProjections(600, (line) => expected[line - 1])
        // The first block keeps one line.
        ..removeRange(1, 255);
      expected.removeRange(0, 255);
      expect(lines.blockLengths, [1, 256, 88]);
      final added = [_line(2), _line(4)];
      lines.insertAll(line, added);
      expected.insertAll(line - 1, added);
      expect(lines.blockLengths, lengths, reason: 'line $line');
      _check(lines, expected);
    }
  });

  test('a block that has become too long is divided', () {
    final expected = [for (var i = 1; i <= 300; i++) _line(1)];
    final lines = LineProjections(300, (line) => expected[line - 1]);
    void insert(int count) {
      final added = [for (var i = 0; i < count; i++) _line(2)];
      lines.insertAll(5, added);
      expected.insertAll(4, added);
      _check(lines, expected);
    }

    insert(256);
    expect(lines.blockLengths, [512, 44]);
    insert(1);
    expect(lines.blockLengths, [256, 256, 1, 44]);
  });

  test('blocks that have become small are joined', () {
    for (final (length, from, to, lengths) in [
      // Also with the next one, which has lost no line
      (600, 101, 500, [200]),
      // As many lines as are usual, and one more
      (768, 101, 356, [256, 256]),
      (768, 102, 356, [101, 156, 256]),
    ]) {
      final expected = [for (var i = 1; i <= length; i++) _line(1 + i % 3)];
      final lines = LineProjections(length, (line) => expected[line - 1])
        ..removeRange(from, to);
      expected.removeRange(from - 1, to);
      expect(lines.blockLengths, lengths);
      _check(lines, expected);
    }
  });

  test('a block that was found last and is gone is not used', () {
    final expected = [for (var i = 1; i <= 1280; i++) _line(1)];
    final lines = LineProjections(1280, (line) => expected[line - 1])
      // The third block keeps one line, then it goes with the fourth. The last
      // one starts before the place where the fourth did, and ends behind it.
      ..removeRange(513, 767)
      ..removeRange(513, 769);
    expected.removeRange(512, 1024);
    expect(lines.blockLengths, [256, 256, 256]);
    expect(lines[700], same(expected[699]));
    _check(lines, expected);
  });

  test('many edits in a row', () {
    final random = math.Random(1);
    for (var run = 0; run < 12; run++) {
      ModelLineProjection create() =>
          _line(1 + random.nextInt(3), isVisible: random.nextInt(4) > 0);
      final expected = [
        for (var i = random.nextInt(1500); i > 0; i--) create(),
      ];
      final lines = LineProjections(
        expected.length,
        (line) => expected[line - 1],
      );
      for (var step = 0; step < 60; step++) {
        switch (random.nextInt(4)) {
          case 0:
            // Some are longer than a block may be.
            final added = [
              for (
                var i = random.nextInt([3, 40, 1200][random.nextInt(3)]);
                i > 0;
                i--
              )
                create(),
            ];
            final at = 1 + random.nextInt(expected.length + 1);
            lines.insertAll(at, added);
            expected.insertAll(at - 1, added);
          case 1 when expected.isNotEmpty:
            final from = 1 + random.nextInt(expected.length);
            final to = math.min(
              expected.length,
              from - 1 + random.nextInt([3, 40, 900][random.nextInt(3)]),
            );
            lines.removeRange(from, to);
            expected.removeRange(from - 1, math.max(from - 1, to));
          case 2:
            // Some hide whole blocks.
            final from = 1 + random.nextInt(expected.length + 1);
            final to = math.min(
              expected.length,
              from + random.nextInt([3, 40, 900][random.nextInt(3)]),
            );
            lines.setHidden([if (from <= to) (from: from, to: to)]);
            for (var i = 0; i < expected.length; i++) {
              expected[i] = lines[i + 1];
              expect(expected[i].isVisible, i + 1 < from || i + 1 > to);
            }
          case _ when expected.isNotEmpty:
            final line = 1 + random.nextInt(expected.length);
            lines[line] = expected[line - 1] = create();
        }
        _check(lines, expected, [
          if (expected.isNotEmpty)
            for (var i = 0; i < 12; i++) 1 + random.nextInt(expected.length),
        ]);
      }
      _check(lines, expected);
    }
  });
}
