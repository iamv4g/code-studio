// Upstream: src/vs/editor/test/browser/view/viewLayer.test.ts

import 'package:donaco/src/editor/browser/view/view_layer.dart';
import 'package:test/test.dart';

class _TestLine(final String id, final List<String> _disposed)
    implements IVisibleLine {
  bool isPinged = false;

  @override
  void invalidate() => isPinged = true;

  @override
  void dispose() => _disposed.add(id);
}

typedef _State = ({int startLineNumber, List<String> lines, List<bool> pinged});

/// Does something with the lines 6 to 9, and gives what was let go and the state
/// behind it.
(List<String>, _State) _after(void Function(VisibleLines<_TestLine>) change) {
  final disposed = <String>[];
  var next = 6;
  final lines = VisibleLines(
    () => _TestLine(next < 10 ? 'old${next++}' : 'new', disposed),
  )..show(6, 9);
  change(lines);
  return (disposed, _stateOf(lines));
}

_State _stateOf(VisibleLines<_TestLine> lines) => (
  startLineNumber: lines.startLineNumber,
  lines: [for (final line in lines.lines) line.id],
  pinged: [for (final line in lines.lines) line.isPinged],
);

void _expect(
  (List<String>, _State) actual,
  List<String> disposed,
  _State state,
) {
  final (actualDisposed, (:startLineNumber, :lines, :pinged)) = actual;
  expect(actualDisposed, disposed);
  expect(startLineNumber, state.startLineNumber);
  expect(lines, state.lines);
  expect(pinged, state.pinged);
}

void main() {
  group('RenderedLinesCollection onLinesDeleted', () {
    for (final (name, from, to, disposed, state)
        in <(String, int, int, List<String>, _State)>[
          (
            'A1',
            3,
            3,
            [],
            (
              startLineNumber: 5,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'A2',
            3,
            4,
            [],
            (
              startLineNumber: 4,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'A3',
            3,
            5,
            [],
            (
              startLineNumber: 3,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'A4',
            3,
            6,
            ['old6'],
            (
              startLineNumber: 3,
              lines: ['old7', 'old8', 'old9'],
              pinged: [false, false, false],
            ),
          ),
          (
            'A5',
            3,
            7,
            ['old6', 'old7'],
            (
              startLineNumber: 3,
              lines: ['old8', 'old9'],
              pinged: [false, false],
            ),
          ),
          (
            'A6',
            3,
            8,
            ['old6', 'old7', 'old8'],
            (startLineNumber: 3, lines: ['old9'], pinged: [false]),
          ),
          (
            'A7',
            3,
            9,
            ['old6', 'old7', 'old8', 'old9'],
            (startLineNumber: 3, lines: [], pinged: []),
          ),
          (
            'A8',
            3,
            10,
            ['old6', 'old7', 'old8', 'old9'],
            (startLineNumber: 3, lines: [], pinged: []),
          ),
          (
            'B1',
            5,
            5,
            [],
            (
              startLineNumber: 5,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'B2',
            5,
            6,
            ['old6'],
            (
              startLineNumber: 5,
              lines: ['old7', 'old8', 'old9'],
              pinged: [false, false, false],
            ),
          ),
          (
            'B3',
            5,
            7,
            ['old6', 'old7'],
            (
              startLineNumber: 5,
              lines: ['old8', 'old9'],
              pinged: [false, false],
            ),
          ),
          (
            'B4',
            5,
            8,
            ['old6', 'old7', 'old8'],
            (startLineNumber: 5, lines: ['old9'], pinged: [false]),
          ),
          (
            'B5',
            5,
            9,
            ['old6', 'old7', 'old8', 'old9'],
            (startLineNumber: 5, lines: [], pinged: []),
          ),
          (
            'B6',
            5,
            10,
            ['old6', 'old7', 'old8', 'old9'],
            (startLineNumber: 5, lines: [], pinged: []),
          ),
          (
            'C1',
            6,
            6,
            ['old6'],
            (
              startLineNumber: 6,
              lines: ['old7', 'old8', 'old9'],
              pinged: [false, false, false],
            ),
          ),
          (
            'C2',
            6,
            7,
            ['old6', 'old7'],
            (
              startLineNumber: 6,
              lines: ['old8', 'old9'],
              pinged: [false, false],
            ),
          ),
          (
            'C3',
            6,
            8,
            ['old6', 'old7', 'old8'],
            (startLineNumber: 6, lines: ['old9'], pinged: [false]),
          ),
          (
            'C4',
            6,
            9,
            ['old6', 'old7', 'old8', 'old9'],
            (startLineNumber: 6, lines: [], pinged: []),
          ),
          (
            'C5',
            6,
            10,
            ['old6', 'old7', 'old8', 'old9'],
            (startLineNumber: 6, lines: [], pinged: []),
          ),
          (
            'D1',
            7,
            7,
            ['old7'],
            (
              startLineNumber: 6,
              lines: ['old6', 'old8', 'old9'],
              pinged: [false, false, false],
            ),
          ),
          (
            'D2',
            7,
            8,
            ['old7', 'old8'],
            (
              startLineNumber: 6,
              lines: ['old6', 'old9'],
              pinged: [false, false],
            ),
          ),
          (
            'D3',
            7,
            9,
            ['old7', 'old8', 'old9'],
            (startLineNumber: 6, lines: ['old6'], pinged: [false]),
          ),
          (
            'D4',
            7,
            10,
            ['old7', 'old8', 'old9'],
            (startLineNumber: 6, lines: ['old6'], pinged: [false]),
          ),
          (
            'E1',
            8,
            8,
            ['old8'],
            (
              startLineNumber: 6,
              lines: ['old6', 'old7', 'old9'],
              pinged: [false, false, false],
            ),
          ),
          (
            'E2',
            8,
            9,
            ['old8', 'old9'],
            (
              startLineNumber: 6,
              lines: ['old6', 'old7'],
              pinged: [false, false],
            ),
          ),
          (
            'E3',
            8,
            10,
            ['old8', 'old9'],
            (
              startLineNumber: 6,
              lines: ['old6', 'old7'],
              pinged: [false, false],
            ),
          ),
          (
            'F1',
            9,
            9,
            ['old9'],
            (
              startLineNumber: 6,
              lines: ['old6', 'old7', 'old8'],
              pinged: [false, false, false],
            ),
          ),
          (
            'F2',
            9,
            10,
            ['old9'],
            (
              startLineNumber: 6,
              lines: ['old6', 'old7', 'old8'],
              pinged: [false, false, false],
            ),
          ),
          (
            'G1',
            10,
            10,
            [],
            (
              startLineNumber: 6,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'G2',
            10,
            11,
            [],
            (
              startLineNumber: 6,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'H1',
            11,
            13,
            [],
            (
              startLineNumber: 6,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
        ]) {
      test(name, () {
        _expect(
          _after((lines) => lines.deleteLines(from, to)),
          disposed,
          state,
        );
      });
    }
  });

  group('RenderedLinesCollection onLineChanged', () {
    for (final (name, lineNumber, isPinged, pinged)
        in <(String, int, bool, List<bool>)>[
          ('3', 3, false, [false, false, false, false]),
          ('4', 4, false, [false, false, false, false]),
          ('5', 5, false, [false, false, false, false]),
          ('6', 6, true, [true, false, false, false]),
          ('7', 7, true, [false, true, false, false]),
          ('8', 8, true, [false, false, true, false]),
          ('9', 9, true, [false, false, false, true]),
          ('10', 10, false, [false, false, false, false]),
          ('11', 11, false, [false, false, false, false]),
        ]) {
      test(name, () {
        late final bool actual;
        _expect(
          _after(
            (lines) => actual = lines.invalidateLines(lineNumber, lineNumber),
          ),
          [],
          (
            startLineNumber: 6,
            lines: ['old6', 'old7', 'old8', 'old9'],
            pinged: pinged,
          ),
        );
        expect(actual, isPinged);
      });
    }
  });

  group('RenderedLinesCollection onLinesInserted', () {
    for (final (name, from, to, disposed, state)
        in <(String, int, int, List<String>, _State)>[
          (
            'A1',
            3,
            3,
            [],
            (
              startLineNumber: 7,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'A2',
            3,
            4,
            [],
            (
              startLineNumber: 8,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'A3',
            3,
            5,
            [],
            (
              startLineNumber: 9,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'A4',
            3,
            6,
            [],
            (
              startLineNumber: 10,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'A5',
            3,
            7,
            [],
            (
              startLineNumber: 11,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'A6',
            3,
            8,
            [],
            (
              startLineNumber: 12,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'A7',
            3,
            9,
            [],
            (
              startLineNumber: 13,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'A8',
            3,
            10,
            [],
            (
              startLineNumber: 14,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'B1',
            5,
            5,
            [],
            (
              startLineNumber: 7,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'B2',
            5,
            6,
            [],
            (
              startLineNumber: 8,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'B3',
            5,
            7,
            [],
            (
              startLineNumber: 9,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'B4',
            5,
            8,
            [],
            (
              startLineNumber: 10,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'B5',
            5,
            9,
            [],
            (
              startLineNumber: 11,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'B6',
            5,
            10,
            [],
            (
              startLineNumber: 12,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'C1',
            6,
            6,
            [],
            (
              startLineNumber: 7,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'C2',
            6,
            7,
            [],
            (
              startLineNumber: 8,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'C3',
            6,
            8,
            [],
            (
              startLineNumber: 9,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'C4',
            6,
            9,
            [],
            (
              startLineNumber: 10,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'C5',
            6,
            10,
            [],
            (
              startLineNumber: 11,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'D1',
            7,
            7,
            ['old9'],
            (
              startLineNumber: 6,
              lines: ['old6', 'new', 'old7', 'old8'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'D2',
            7,
            8,
            ['old8', 'old9'],
            (
              startLineNumber: 6,
              lines: ['old6', 'new', 'new', 'old7'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'D3',
            7,
            9,
            ['old7', 'old8', 'old9'],
            (startLineNumber: 6, lines: ['old6'], pinged: [false]),
          ),
          (
            'D4',
            7,
            10,
            ['old7', 'old8', 'old9'],
            (startLineNumber: 6, lines: ['old6'], pinged: [false]),
          ),
          (
            'E1',
            8,
            8,
            ['old9'],
            (
              startLineNumber: 6,
              lines: ['old6', 'old7', 'new', 'old8'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'E2',
            8,
            9,
            ['old8', 'old9'],
            (
              startLineNumber: 6,
              lines: ['old6', 'old7'],
              pinged: [false, false],
            ),
          ),
          (
            'E3',
            8,
            10,
            ['old8', 'old9'],
            (
              startLineNumber: 6,
              lines: ['old6', 'old7'],
              pinged: [false, false],
            ),
          ),
          (
            'F1',
            9,
            9,
            ['old9'],
            (
              startLineNumber: 6,
              lines: ['old6', 'old7', 'old8'],
              pinged: [false, false, false],
            ),
          ),
          (
            'F2',
            9,
            10,
            ['old9'],
            (
              startLineNumber: 6,
              lines: ['old6', 'old7', 'old8'],
              pinged: [false, false, false],
            ),
          ),
          (
            'G1',
            10,
            10,
            [],
            (
              startLineNumber: 6,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'G2',
            10,
            11,
            [],
            (
              startLineNumber: 6,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
          (
            'H1',
            11,
            13,
            [],
            (
              startLineNumber: 6,
              lines: ['old6', 'old7', 'old8', 'old9'],
              pinged: [false, false, false, false],
            ),
          ),
        ]) {
      test(name, () {
        _expect(
          _after((lines) => lines.insertLines(from, to)),
          disposed,
          state,
        );
      });
    }
  });

  group('RenderedLinesCollection onTokensChanged', () {
    for (final (name, from, to, isPinged, pinged)
        in <(String, int, int, bool, List<bool>)>[
          ('A', 3, 3, false, [false, false, false, false]),
          ('B', 3, 5, false, [false, false, false, false]),
          ('C', 3, 6, true, [true, false, false, false]),
          ('D', 6, 6, true, [true, false, false, false]),
          ('E', 5, 10, true, [true, true, true, true]),
          ('F', 8, 9, true, [false, false, true, true]),
          ('G', 8, 11, true, [false, false, true, true]),
          ('H', 10, 10, false, [false, false, false, false]),
          ('I', 10, 11, false, [false, false, false, false]),
        ]) {
      test(name, () {
        late final bool actual;
        _expect(
          _after((lines) => actual = lines.invalidateLines(from, to)),
          [],
          (
            startLineNumber: 6,
            lines: ['old6', 'old7', 'old8', 'old9'],
            pinged: pinged,
          ),
        );
        expect(actual, isPinged);
      });
    }
  });

  group('VisibleLines, not in upstream:', () {
    test('shows other lines and keeps those that are shown already', () {
      for (final (start, end, disposed, lines) in [
        (6, 9, <String>[], ['old6', 'old7', 'old8', 'old9']),
        (5, 8, ['old9'], ['new', 'old6', 'old7', 'old8']),
        (7, 11, ['old6'], ['old7', 'old8', 'old9', 'new', 'new']),
        (7, 8, ['old6', 'old9'], ['old7', 'old8']),
        (
          4,
          10,
          <String>[],
          ['new', 'new', 'old6', 'old7', 'old8', 'old9', 'new'],
        ),
        (9, 10, ['old6', 'old7', 'old8'], ['old9', 'new']),
        (10, 11, ['old6', 'old7', 'old8', 'old9'], ['new', 'new']),
        (4, 5, ['old6', 'old7', 'old8', 'old9'], ['new', 'new']),
      ]) {
        _expect(_after((all) => all.show(start, end)), disposed, (
          startLineNumber: start,
          lines: lines,
          pinged: List.filled(lines.length, false),
        ));
      }
    });

    test('has the lines by their numbers', () {
      _after((lines) {
        expect(lines.endLineNumber, 9);
        expect([5, 6, 9, 10].map((i) => lines[i]?.id), [
          null,
          'old6',
          'old9',
          null,
        ]);
      });
    });

    test('has no lines after it was cleared, and changes nothing then', () {
      _expect(
        _after(
          (lines) => lines
            ..clear()
            ..deleteLines(1, 1)
            ..insertLines(1, 3),
        ),
        ['old6', 'old7', 'old8', 'old9'],
        (startLineNumber: 1, lines: [], pinged: []),
      );
      _after((lines) {
        lines.clear();
        expect(lines.endLineNumber, 0);
        expect(lines[1], null);
        expect(lines.invalidateLines(1, 1), false);
      });
    });
  });

  test('has no line before it shows one, and after it has let all go', () {
    final lines = VisibleLines(() => _TestLine('', []));
    void check() {
      expect((lines.startLineNumber, lines.endLineNumber), (1, 0));
      expect(lines[1], isNull);
    }

    check();
    lines.show(6, 9);
    lines.clear();
    check();
  });
}
