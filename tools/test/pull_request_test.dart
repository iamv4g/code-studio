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
    expect(parsePullRequest(answer([])), (
      title: 'ci: a title',
      body: '',
      base: 'main',
      head: 'c56e37be',
      baseChanged: null,
    ));
    expect(
      parsePullRequest(
        answer([
          {'createdAt': '2026-12-27T14:11:15Z'},
        ]),
      ).baseChanged,
      changed,
    );
    for (final wrong in [
      {'data': null},
      answer(['']),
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
    expect(triedOnPresentBase(null, []), isTrue);
  });

  test('another base needs a round that began later', () {
    expect(triedOnPresentBase(changed, []), isFalse);
    expect(triedOnPresentBase(changed, [after(-3600)]), isFalse);
    expect(triedOnPresentBase(changed, [after(0)]), isFalse);
    expect(triedOnPresentBase(changed, [after(-3600), after(8)]), isTrue);
  });
}
