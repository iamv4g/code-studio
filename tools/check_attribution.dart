/// Fails when a commit message or a pull request credits an AI assistant.
///
/// Usage:
///   dart tools/check_attribution.dart --file PATH    one message
///   dart tools/check_attribution.dart --range A..B   commits of a range
///
/// The PR_TITLE and PR_BODY environment variables are checked when set.
library;

import 'dart:io';

import 'package:code_studio_tools/attribution.dart';

void main(List<String> arguments) {
  final messages = <String, String>{
    for (final name in ['PR_TITLE', 'PR_BODY'])
      name: Platform.environment[name] ?? '',
  };
  switch (arguments) {
    case ['--file', final path]:
      messages[path] = File(path).readAsStringSync();
    case ['--range', final range]:
      final log = Process.runSync('git', [
        'log',
        '--format=%H%n%an%n%B%x00',
        range,
      ]);
      if (log.exitCode != 0) {
        stderr.write(log.stderr);
        exit(2);
      }
      for (final entry in (log.stdout as String).split('\x00')) {
        final text = entry.trim();
        if (text.isEmpty) continue;
        final [hash, author, ...body] = text.split('\n');
        messages['commit $hash'] = 'Author: $author\n${body.join('\n')}';
      }
    case []:
      break;
    default:
      stderr.writeln('Expected --file <path> or --range <a..b>.');
      exit(64);
  }

  var failed = false;
  for (final MapEntry(key: source, value: message) in messages.entries) {
    for (final line in findAttributions(message)) {
      stderr.writeln('$source: AI attribution is not allowed: $line');
      failed = true;
    }
  }
  if (failed) exit(1);
}
