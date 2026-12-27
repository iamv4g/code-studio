/// Whether a change of the text of a pull request needs a new round of CI.
library;

/// When a pull request got another base, and [from] which one.
typedef BaseChange = ({DateTime at, String from});

/// What GitHub says about an open pull request.
typedef PullRequest = ({
  String title,
  String body,
  String base,
  String head,

  /// In their order.
  List<BaseChange> baseChanges,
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
      baseChanges: [
        for (final change in changes)
          if (change case {
            'createdAt': final String at,
            'from': final String from,
          })
            (at: .parse(at), from: from)
          else
            throw FormatException('Expected a change of the base', change),
      ],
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
      timelineItems(last: 100, itemTypes: [BASE_REF_CHANGED_EVENT, AUTOMATIC_BASE_CHANGE_SUCCEEDED_EVENT]) {
        nodes {
          ... on BaseRefChangedEvent { createdAt from: previousRefName }
          ... on AutomaticBaseChangeSucceededEvent { createdAt from: oldBase }
        }
      }
    }
  }
}
''';

/// Whether the newest of the rounds of CI, which began at [rounds], tried this
/// head on its present [base].
///
/// Only the results of the newest one count for GitHub. A round takes the base of
/// the moment at which it begins, also when its jobs are started again, so that
/// it is right when the base has gone away since and come back. If the base
/// changed in the same second, it may have either.
bool triedOnPresentBase(
  String base,
  List<BaseChange> changes,
  List<DateTime> rounds,
) {
  if (changes.isEmpty) return true;
  if (rounds.isEmpty) return false;
  final begin = rounds.reduce((a, b) => a.isAfter(b) ? a : b);
  final next = changes.where((it) => !it.at.isBefore(begin)).firstOrNull;
  return next == null || next.at.isAfter(begin) && next.from == base;
}
