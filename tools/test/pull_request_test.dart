import 'package:code_studio_tools/pull_request.dart';
import 'package:test/test.dart';

void main() {
  final changed = DateTime.utc(2026, 12, 27, 14, 11, 15);
  DateTime after(int seconds) => changed.add(Duration(seconds: seconds));

  test('reads what GitHub answers', () {
    Map<String, Object?> answer(List<Object?> changes) => {
      'data': {
        'repository': {
          'pullRequest': {
            'title': 'ci: a title',
            'body': '',
            'baseRefName': 'main',
            'headRefOid': 'c56e37be',
            'timelineItems': {'nodes': changes},
          },
        },
      },
    };
    final (:title, :body, :base, :head, :baseChanges) = parsePullRequest(
      answer([]),
    );
    expect((title, body, base, head), ('ci: a title', '', 'main', 'c56e37be'));
    expect(baseChanges, isEmpty);
    expect(
      parsePullRequest(
        answer([
          {'createdAt': '2026-12-27T14:11:15Z', 'from': 'ci/a'},
        ]),
      ).baseChanges,
      [(at: changed, from: 'ci/a')],
    );
    for (final wrong in [
      {'data': null},
      answer(['']),
      answer([
        {'createdAt': '2026-12-27T14:11:15Z'},
      ]),
    ]) {
      expect(() => parsePullRequest(wrong), throwsFormatException);
    }
  });

  test('counts the rounds of this pull request and those of a fork', () {
    Object run(int second, List<int> numbers) => {
      'created_at': '2026-12-27T14:11:0${second}Z',
      'pull_requests': [
        for (final number in numbers) {'number': number},
      ],
    };
    expect(
      parseRounds({
        'workflow_runs': [
          run(1, [205]),
          run(2, [203]),
          run(3, []),
          run(4, [203, 205]),
        ],
      }, 205),
      [
        for (final second in [1, 3, 4])
          DateTime.utc(2026, 12, 27, 14, 11, second),
      ],
    );
    expect(
      () => parseRounds({'message': 'Not Found'}, 205),
      throwsFormatException,
    );
  });

  test('the first base needs no other round', () {
    expect(triedOnPresentBase('main', [], []), isTrue);
    expect(triedOnPresentBase('main', [], [after(0)]), isTrue);
  });

  test('another base needs a round that began later', () {
    bool tried(List<DateTime> rounds) =>
        triedOnPresentBase('main', [(at: changed, from: 'ci/a')], rounds);
    expect(tried([]), isFalse);
    expect(tried([after(-3600)]), isFalse);
    expect(tried([after(0)]), isFalse);
    expect(tried([after(-3600), after(8)]), isTrue);
    expect(tried([after(8), after(-3600)]), isTrue);
  });

  test('a base that went and came back needs no other round', () {
    // As in #216.
    final changes = [
      (at: changed, from: 'main'),
      (at: after(210), from: 'ci/a'),
    ];
    bool tried(List<int> rounds) =>
        triedOnPresentBase('main', changes, rounds.map(after).toList());
    expect(tried([-1]), isTrue);
    expect(tried([0]), isFalse);
    expect(tried([100]), isFalse);
    expect(tried([210]), isFalse);
    expect(tried([211]), isTrue);
    // The results of the second one are those that count.
    expect(tried([-1, 100]), isFalse);
    expect(tried([-1, 100, 211]), isTrue);
  });
}
