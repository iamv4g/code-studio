/// Says how full the Claude Code sessions of this repository are.
library;

import 'dart:convert';

/// From this many tokens on a session begins no new group, see "One session,
/// one group" in `port/loop.md`.
const kRenewalLimit = 200000;

/// A running session. [context] is null when its transcript does not tell it.
class const Session({
  required final String id,
  required final String name,
  required final String status,
  required final int? context,
}) {
  bool get isFull => (context ?? 0) >= kRenewalLimit;

  bool get isWaiting => status == 'waiting';

  /// Why somebody has to look at the session, or null.
  String? get concern => switch (this) {
    Session(isWaiting: true) => 'waits for an answer in its window',
    Session(isFull: true) => 'is full: no new group, hand over',
    _ => null,
  };
}

/// The sessions in the output of `claude agents --json` that work in [root] or
/// in a directory below it.
List<Session> parseSessions(
  String json, {
  required String root,
  required int? Function(String id) contextOf,
}) => [
  for (final entry in jsonDecode(json) as List<Object?>)
    if (entry case {'sessionId': final String id, 'cwd': final String directory}
        when directory == root || directory.startsWith('$root/'))
      Session(
        id: id,
        name: switch (entry) {
          {'name': final String name} => name,
          _ => id,
        },
        status: switch (entry) {
          {'status': final String status} => status,
          _ => 'unknown',
        },
        context: contextOf(id),
      ),
];

/// The tokens that the last answer in [lines] of a transcript had before it,
/// with those from the cache. Null when no line has an answer of the session
/// itself: those of its agents have a context of their own.
///
/// The form of a transcript is not documented and may change, so a line in
/// another form is passed over.
int? contextTokens(List<String> lines) {
  for (final line in lines.reversed) {
    if (!line.contains('"usage"')) continue;
    final Object? entry;
    try {
      entry = jsonDecode(line);
    } on FormatException {
      continue;
    }
    if (entry
        case {
          'type': 'assistant',
          'message': {
            'usage': {
              'input_tokens': final int input,
              'cache_creation_input_tokens': final int written,
              'cache_read_input_tokens': final int read,
            },
          },
        }
        when entry['isSidechain'] != true && input + written + read > 0) {
      return input + written + read;
    }
  }
  return null;
}

/// The sessions of [now] with a concern that they did not have in [before].
List<Session> newConcerns(List<Session> before, List<Session> now) {
  final known = {for (final session in before) (session.id, session.concern)};
  return [
    for (final session in now)
      if (session.concern != null &&
          !known.contains((session.id, session.concern)))
        session,
  ];
}

/// One line for each session, the fullest first.
String formatSessions(List<Session> sessions) {
  final sorted = [...sessions]
    ..sort((a, b) => (b.context ?? 0).compareTo(a.context ?? 0));
  return [
    for (final Session(:name, :status, :context, :concern) in sorted)
      [
        switch (context) {
          final tokens? => '${tokens ~/ 1000}k'.padLeft(5),
          null => '    ?',
        },
        status.padRight(8),
        concern == null ? name : '$name $concern',
      ].join('  '),
  ].join('\n');
}
