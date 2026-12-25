// Upstream: src/vs/base/test/common/diff/diff.test.ts
import 'dart:typed_data';

import 'package:donaco/src/base/common/diff/diff.dart';
import 'package:donaco/src/base/common/diff/diff_change.dart';
import 'package:test/test.dart';

void main() {
  group('Diff', () {
    test('LcsDiff - different strings tests', () {
      _lcsTest('heLLo world', 'hello orlando', 'heo orld');
      _lcsTest('abcde', 'acd', 'acd'); // simple
      _lcsTest('abcdbce', 'bcede', 'bcde'); // skip
      _lcsTest('abcdefgabcdefg', 'bcehafg', 'bceafg'); // long
      _lcsTest('abcde', 'fgh', ''); // no match
      _lcsTest('abcfabc', 'fabc', 'fabc');
      _lcsTest('0azby0', '9axbzby9', 'azby');
      _lcsTest('0abc00000', '9a1b2c399999', 'abc');

      _lcsTest('fooBar', 'myfooBar', 'fooBar'); // all insertions
      _lcsTest('fooBar', 'fooMyBar', 'fooBar'); // all insertions
      _lcsTest('fooBar', 'fooBar', 'fooBar'); // identical sequences
    });

    test('stringDiff does not split surrogate pairs', () {
      for (final pretty in [false, true]) {
        expect(stringDiff('𫟹', '𫔍', pretty: pretty), const [
          DiffChange(0, 2, 0, 2),
        ]);
        expect(stringDiff('a😀b', 'a😃b', pretty: pretty), const [
          DiffChange(1, 2, 1, 2),
        ]);
        expect(stringDiff('😀a', '😀b', pretty: pretty), const [
          DiffChange(2, 1, 2, 1),
        ]);
      }
    });

    test(
      'stringDiff maps insertions and deletions at surrogate pair boundaries',
      () {
        expect(stringDiff('a', 'a😀', pretty: false), const [
          DiffChange(1, 0, 1, 2),
        ]);
        expect(stringDiff('😀a', 'a', pretty: false), const [
          DiffChange(0, 2, 0, 0),
        ]);
      },
    );
  });

  group('Diff - Ported from VS', () {
    test('using continue processing predicate to quit early', () {
      const left = 'abcdef';
      const right = 'abxxcyyydzzzzezzzzzzzzzzzzzzzzzzzzf';
      List<DiffChange> diff(
        bool Function(int leftIndex, int longestMatchSoFar) predicate,
      ) => LcsDiff(
        .ofText(left),
        .ofText(right),
        continueProcessing: predicate,
      ).computeDiff(pretty: true).changes;

      // We use a long non-matching portion at the end of the right-side string,
      // so the backwards tracking logic doesn't get there first.
      var predicateCallCount = 0;
      var changes = diff((leftIndex, _) {
        expect(predicateCallCount, 0);
        predicateCallCount++;
        expect(leftIndex, 1);
        // cancel processing
        return false;
      });
      expect(predicateCallCount, 1);
      // Doesn't include 'c', 'd', or 'e', since we quit on the first request
      _assertAnswer(left, right, changes, 'abf');

      // Cancel after the first match ('c')
      changes = diff((_, longestMatchSoFar) {
        // We never see a match of length > 1
        expect(longestMatchSoFar, lessThanOrEqualTo(1));
        // Continue processing as long as there hasn't been a match made.
        return longestMatchSoFar < 1;
      });
      _assertAnswer(left, right, changes, 'abcf');

      // Cancel after the second match ('d')
      changes = diff((_, longestMatchSoFar) {
        // We never see a match of length > 2
        expect(longestMatchSoFar, lessThanOrEqualTo(2));
        // Continue processing as long as there hasn't been a match made.
        return longestMatchSoFar < 2;
      });
      _assertAnswer(left, right, changes, 'abcdf');

      // Cancel *one iteration* after the second match ('d')
      var hitSecondMatch = false;
      changes = diff((_, longestMatchSoFar) {
        // We never see a match of length > 2
        expect(longestMatchSoFar, lessThanOrEqualTo(2));
        final hitYet = hitSecondMatch;
        hitSecondMatch = longestMatchSoFar > 1;
        // Continue processing as long as there hasn't been a match made.
        return !hitYet;
      });
      _assertAnswer(left, right, changes, 'abcdf');

      // Cancel after the third and final match ('e')
      changes = diff((_, longestMatchSoFar) {
        // We never see a match of length > 3
        expect(longestMatchSoFar, lessThanOrEqualTo(3));
        // Continue processing as long as there hasn't been a match made.
        return longestMatchSoFar < 3;
      });
      _assertAnswer(left, right, changes, 'abcdef');
    });
  });

  // Our own. The scenario lcsDiff compares with upstream.
  group('LcsDiff', () {
    DiffResult diff(
      DiffSequence original,
      DiffSequence modified, {
      int? rounds,
      bool pretty = true,
    }) {
      var count = 0;
      return LcsDiff(
        original,
        modified,
        continueProcessing: rounds == null ? null : (_, _) => ++count < rounds,
      ).computeDiff(pretty: pretty);
    }

    // Lines are equal when they are without the spaces at their ends.
    List<DiffChange> ofLines(String original, String modified) {
      final numbers = <String, int>{};
      DiffSequence sequence(String text) {
        final lines = text.split('|');
        final texts = [for (final line in lines) line.trim()];
        return DiffSequence(
          Int32List.fromList([
            for (final text in texts)
              numbers.putIfAbsent(text, () => numbers.length),
          ]),
          texts,
          lines,
        );
      }

      return diff(sequence(original), sequence(modified)).changes;
    }

    test('says that a part is changed when it has no time to look at it', () {
      // The first round ends without an equal element. Upstream says that the
      // first letter did not change, see port/notes/diff.md.
      final result = diff(.ofText('ab'), .ofText('cd'), rounds: 1);
      expect(result.quitEarly, true);
      expect(result.changes, const [DiffChange(0, 2, 0, 2)]);
    });

    test('gives a new list each time that it is asked', () {
      final lcsDiff = LcsDiff(.ofText('xaay'), .ofText('xaaay'));
      final first = lcsDiff.computeDiff(pretty: false).changes;
      final before = [...first];
      final second = lcsDiff.computeDiff(pretty: true).changes;
      expect(first, before);
      expect(second, hasLength(1));
      expect(second, isNot(same(first)));
    });

    group('after 1448 rounds', () {
      /// [middle] between [before] and [after] elements that no other sequence
      /// has.
      DiffSequence between(
        int before,
        List<int> middle,
        int after, {
        required int first,
      }) => DiffSequence(
        Int32List.fromList([
          for (var i = 0; i < before; i++) first + i,
          ...middle,
          for (var i = before; i < before + after; i++) first + i,
        ]),
      );

      test('divides the sequences, and takes another way', () {
        String diffOf(int after) => diff(
          between(361, [1, 0, 0, 1, 1, 1], after, first: 1000),
          between(361, [1, 1, 1, 1, 1, 1], after, first: 5000),
          pretty: false,
        ).changes.join(' ');
        // The ways meet in the round 1448, and in 1449. Both as upstream.
        expect(
          diffOf(1085),
          '[0, 361) -> [0, 361) [362, 364) -> [362, 362) '
          '[367, 1452) -> [365, 1452)',
        );
        expect(
          diffOf(1086),
          '[0, 361) -> [0, 361) [362, 364) -> [362, 364) '
          '[367, 1453) -> [367, 1453)',
        );
      });

      test('knows no equal elements when the caller ends the search', () {
        String diffOf(int rounds) {
          final result = diff(
            between(1, [0], 3000, first: 1000),
            between(1, [0], 3000, first: 5000),
            rounds: rounds,
            pretty: false,
          );
          expect(result.quitEarly, true);
          return result.changes.join(' ');
        }

        expect(diffOf(1448), '[0, 1) -> [0, 1) [2, 3002) -> [2, 3002)');
        expect(diffOf(1449), '[0, 3002) -> [0, 3002)');
      });
    });

    test('ends a pretty change at an empty line', () {
      expect(ofLines('a|b||c', 'a|b||x|b||c'), const [DiffChange(3, 0, 3, 3)]);
      expect(ofLines('a|{|}||c', 'a|{|}||{|}||c'), const [
        DiffChange(4, 0, 4, 3),
      ]);
      // It moves up only to an empty line.
      expect(ofLines('}||}|', '}|||}|'), const [DiffChange(2, 0, 2, 1)]);
    });

    test('counts a good place in each sequence as one', () {
      // Here the original sequence has one, its last line. One line up the
      // modified one has the empty line, which is no better.
      expect(ofLines('s|u|t|e', 's|u|t|q||t|e|z'), const [
        DiffChange(3, 0, 3, 3),
        DiffChange(4, 0, 7, 1),
      ]);
    });

    test('prefers the longer of two lines that both could stay', () {
      expect(ofLines('x|a|long line|y', 'z|long line|a|w'), const [
        DiffChange(0, 2, 0, 1),
        DiffChange(3, 1, 2, 2),
      ]);
    });

    test(
      'does not move a change to a line that is only equal when trimmed',
      () {
        // Moved down by one line, it would end with `a`, and ` a` would stay.
        expect(ofLines('b|a', 'a|b| a|a'), const [
          DiffChange(0, 0, 0, 1),
          DiffChange(1, 0, 2, 1),
        ]);
        expect(ofLines('b|a', 'a|b|a|a'), const [
          DiffChange(0, 0, 0, 1),
          DiffChange(2, 0, 3, 1),
        ]);
      },
    );
  });

  test('changes are equal by their values', () {
    // Not a constant, which would be the same object.
    DiffChange between(int start) => .between(start, 3, 4, 4);
    final change = between(1);
    expect(change, between(1));
    expect(change.hashCode, between(1).hashCode);
    expect(change, const DiffChange(1, 2, 4, 0));
    for (final other in const [
      DiffChange(0, 2, 4, 0),
      DiffChange(1, 1, 4, 0),
      DiffChange(1, 2, 3, 0),
      DiffChange(1, 2, 4, 1),
    ]) {
      expect(change, isNot(other));
    }
    expect('$change', '[1, 3) -> [4, 4)');
  });
}

void _lcsTest(String original, String modified, String answer) {
  _lcsInnerTest(original, modified, answer);
  for (var i = 2; i <= 5; i++) {
    _lcsInnerTest(
      original * (1 << i),
      modified * (1 << i),
      answer * (1 << i),
      onlyLength: true,
    );
  }
}

void _lcsInnerTest(
  String original,
  String modified,
  String answer, {
  bool onlyLength = false,
}) {
  final (:changes, quitEarly: _) = LcsDiff(
    .ofText(original),
    .ofText(modified),
  ).computeDiff(pretty: false);
  _assertAnswer(original, modified, changes, answer, onlyLength: onlyLength);
}

/// [answer] is what the [changes] leave of both strings.
void _assertAnswer(
  String original,
  String modified,
  List<DiffChange> changes,
  String answer, {
  bool onlyLength = false,
}) {
  final leftOfOriginal = StringBuffer();
  final leftOfModified = StringBuffer();
  var originalEnd = 0;
  var modifiedEnd = 0;
  for (final change in changes) {
    leftOfOriginal.write(original.substring(originalEnd, change.originalStart));
    leftOfModified.write(modified.substring(modifiedEnd, change.modifiedStart));
    originalEnd = change.originalEnd;
    modifiedEnd = change.modifiedEnd;
  }
  leftOfOriginal.write(original.substring(originalEnd));
  leftOfModified.write(modified.substring(modifiedEnd));

  if (onlyLength) {
    expect(leftOfOriginal.length, answer.length);
    expect(leftOfModified.length, answer.length);
  } else {
    expect('$leftOfOriginal', answer);
    expect('$leftOfModified', answer);
  }
}
