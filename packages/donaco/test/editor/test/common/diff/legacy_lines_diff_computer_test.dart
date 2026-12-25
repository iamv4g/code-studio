import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/algorithms/diff_algorithm.dart';
import 'package:donaco/src/editor/common/diff/legacy_lines_diff_computer.dart';
import 'package:test/test.dart';

/// Our own tests. Those of upstream are in `diff_computer_test.dart` and
/// `fixtures_test.dart`, and the scenario `legacyLinesDiff` compares with it.
void main() {
  List<String> diff(
    List<String> original,
    List<String> modified, {
    bool ignoreTrimWhitespace = false,
  }) => [
    for (final change
        in const LegacyLinesDiffComputer()
            .computeDiff(
              original,
              modified,
              LinesDiffComputerOptions(
                ignoreTrimWhitespace: ignoreTrimWhitespace,
                computeMoves: true,
              ),
            )
            .changes)
      '$change ${change.innerChanges?.join(' ')}',
  ];

  test('misses some changes of the whitespace after a line, as upstream', () {
    // Upstream takes both characters from the original line.
    expect(diff(['a\t'], ['a ']), isEmpty);
    expect(diff(['a '], ['a\t\t']), [
      '{[1,2)->[1,2)} {[1,3 -> 1,3]->[1,3 -> 1,4]}',
    ]);
  });

  test('changes that are close to each other become one', () {
    expect(diff(['a12b'], ['x12y']), [
      '{[1,2)->[1,2)} {[1,1 -> 1,5]->[1,1 -> 1,5]}',
    ]);
    expect(diff(['a123b'], ['x123y']), [
      '{[1,2)->[1,2)} {[1,1 -> 1,2]->[1,1 -> 1,2]} {[1,5 -> 1,6]->[1,5 -> 1,6]}',
    ]);
  });

  test('20 lines have no changes of characters', () {
    List<String> lines(int count, String text) => [
      for (var i = 0; i < count; i++) '$i $text',
    ];
    bool hasCharacters(int original, int modified) => !diff(
      lines(original, 'a'),
      lines(modified, 'b'),
    ).single.endsWith('null');
    expect(hasCharacters(19, 19), true);
    expect(hasCharacters(20, 19), false);
    expect(hasCharacters(19, 20), false);
  });

  group('the time', () {
    const original = ['a', 'b', 'same', 'cd'];
    const modified = ['x', 'same', 'ce'];

    test('is at most five seconds for the characters', () {
      List<Duration> limits(Duration time) {
        final result = <Duration>[];
        LegacyLinesDiffComputer(
          createTimeout: (time) {
            result.add(time);
            return const InfiniteTimeout();
          },
        ).computeDiff(
          original,
          modified,
          LinesDiffComputerOptions(
            ignoreTrimWhitespace: false,
            maxComputationTime: time,
            computeMoves: false,
          ),
        );
        return result;
      }

      const second = Duration(seconds: 1);
      expect(limits(second * 3), [second * 3, second * 3]);
      expect(limits(second * 8), [second * 8, second * 5]);
    });

    test('is not asked for without a limit', () {
      final diff =
          LegacyLinesDiffComputer(
            createTimeout: (_) => throw StateError('no limit'),
          ).computeDiff(
            original,
            modified,
            const LinesDiffComputerOptions(
              ignoreTrimWhitespace: false,
              computeMoves: false,
            ),
          );
      expect(diff.hitTimeout, false);
    });

    test('that is over gives one change without changes of characters', () {
      final diff = LegacyLinesDiffComputer(createTimeout: (_) => _Expired())
          .computeDiff(
            original,
            modified,
            const LinesDiffComputerOptions(
              ignoreTrimWhitespace: false,
              maxComputationTime: Duration(seconds: 1),
              computeMoves: false,
            ),
          );
      expect(diff.hitTimeout, true);
      expect('${diff.changes}', '[{[1,5)->[1,4)}]');
      expect(diff.changes.single.innerChanges, null);
    });
  });
}

class _Expired implements ITimeout {
  @override
  bool get isValid => false;
}
