/// Fails when the title or the text of a pull request credits an AI assistant,
/// or when the last round of CI tried it on another base.
///
/// Usage: dart run tools/check_pull_request.dart OWNER/NAME NUMBER
///
/// It asks GitHub for the present state and not the event that started it. With
/// the event, a job that is started again would read an old text, and an edit of
/// the text would hide that the base has changed.
library;

import 'dart:convert';
import 'dart:io';

import 'package:code_studio_tools/attribution.dart';
import 'package:code_studio_tools/pull_request.dart';

Future<void> main(List<String> arguments) async {
  final [repository, last] = arguments;
  final number = int.parse(last);
  final [owner, name] = repository.split('/');
  final pullRequest = parsePullRequest(
    _ask([
      'graphql',
      ...['-f', 'query=$pullRequestQuery'],
      ...['-f', 'owner=$owner', '-f', 'name=$name', '-F', 'number=$number'],
    ]),
  );

  final problems = [
    for (final text in [pullRequest.title, pullRequest.body])
      for (final line in findAttributions(text))
        'AI attribution is not allowed: $line',
  ];

  // After a push, the round of CI begins together with this check.
  var tried = false;
  for (var attempt = 0; attempt < 6 && !tried; attempt++) {
    if (attempt > 0) await Future<void>.delayed(const Duration(seconds: 10));
    tried = triedOnPresentBase(
      pullRequest.base,
      pullRequest.baseChanges,
      _rounds(repository, number, pullRequest.head),
    );
  }
  if (!tried) {
    problems.add(
      'The base is now ${pullRequest.base}, and CI has not tried '
      '${pullRequest.head} on it: merge the base into the branch and push.',
    );
  }
  problems.forEach(stderr.writeln);
  if (problems.isNotEmpty) exit(1);
}

/// When the rounds of CI of the pull request with this [head] began.
List<DateTime> _rounds(String repository, int number, String head) =>
    parseRounds(
      _ask([
        'repos/$repository/actions/workflows/ci.yml/runs'
            '?event=pull_request&head_sha=$head&per_page=100',
      ]),
      number,
    );

Object? _ask(List<String> arguments) {
  final result = Process.runSync('gh', ['api', ...arguments]);
  if (result.exitCode != 0) {
    stderr.write(result.stderr);
    exit(2);
  }
  return jsonDecode(result.stdout as String);
}
