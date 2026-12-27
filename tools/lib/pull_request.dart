/// Whether a change of the text of a pull request needs a new round of CI.
library;

/// What GitHub says about an open pull request.
typedef PullRequest = ({
  String title,
  String body,
  String base,
  String head,

  /// When it last got another base, or null if it has its first one.
  DateTime? baseChanged,
});

/// Reads [PullRequest] from the answer to [pullRequestQuery].
PullRequest parsePullRequest(Object? answer) {
  if (answer case {
    'data': {
      'repository': {
        'pullRequest': {
          'title': final String title,
          'body': final String body,
          'baseRefName': final String base,
          'headRefOid': final String head,
          'timelineItems': {'nodes': final List<Object?> changes},
        },
      },
    },
  }) {
    return (
      title: title,
      body: body,
      base: base,
      head: head,
      baseChanged: switch (changes) {
        [] => null,
        [..., {'createdAt': final String time}] => .parse(time),
        _ => throw FormatException('Expected the time of a change', changes),
      },
    );
  }
  throw FormatException('Expected a pull request', answer);
}

/// Reads from the list of the rounds of CI when those of the pull request
/// [number] began.
List<DateTime> parseRounds(Object? answer, int number) {
  if (answer case {'workflow_runs': final List<Object?> runs}) {
    return [
      for (final run in runs)
        // Two pull requests with other bases can have the same head. A round of
        // a fork has an empty list.
        if (run
            case {
              'created_at': final String begin,
              'pull_requests': final List<Object?> pullRequests,
            }
            when pullRequests.isEmpty ||
                pullRequests.any((p) => p is Map && p['number'] == number))
          .parse(begin),
    ];
  }
  throw FormatException('Expected the rounds of CI', answer);
}

/// GitHub changes the base itself when the pull request below is merged.
const pullRequestQuery = r'''
query($owner: String!, $name: String!, $number: Int!) {
  repository(owner: $owner, name: $name) {
    pullRequest(number: $number) {
      title
      body
      baseRefName
      headRefOid
      timelineItems(last: 1, itemTypes: [BASE_REF_CHANGED_EVENT, AUTOMATIC_BASE_CHANGE_SUCCEEDED_EVENT]) {
        nodes {
          ... on BaseRefChangedEvent { createdAt }
          ... on AutomaticBaseChangeSucceededEvent { createdAt }
        }
      }
    }
  }
}
''';

/// Whether one of the rounds of CI, which began at [rounds], tried this head on
/// its present base.
///
/// A round takes the base of the moment at which it begins, also when its jobs
/// are started again. A round of the same second does not count: it may have the
/// old one.
bool triedOnPresentBase(DateTime? baseChanged, Iterable<DateTime> rounds) =>
    baseChanged == null || rounds.any((begin) => begin.isAfter(baseChanged));
