/// Fetches the pinned VS Code sources into `upstream/`.
///
/// Usage: dart run tools/fetch_upstream.dart
library;

import 'dart:convert';
import 'dart:io';

Future<void> main() async {
  final pin = jsonDecode(
    File('port/upstream.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final commit = pin['commit']! as String;
  final paths = (pin['paths']! as List<Object?>).cast<String>();

  if (!Directory('upstream/.git').existsSync()) {
    await _git([
      'clone',
      '--quiet',
      '--depth=1',
      '--filter=blob:none',
      '--sparse',
      '--branch=${pin['version']}',
      '-c',
      'advice.detachedHead=false',
      pin['repository']! as String,
      'upstream',
    ]);
  }
  await _git(['-C', 'upstream', 'sparse-checkout', 'set', ...paths]);

  final head = await Process.run('git', [
    '-C',
    'upstream',
    'rev-parse',
    'HEAD',
  ]);
  final actual = (head.stdout as String).trim();
  if (actual != commit) {
    stderr.writeln('upstream/ is at $actual, but the pin is $commit.');
    exit(1);
  }
  stdout.writeln('upstream/ is VS Code ${pin['version']} ($commit).');
}

Future<void> _git(List<String> arguments) async {
  final process = await Process.start(
    'git',
    arguments,
    mode: ProcessStartMode.inheritStdio,
  );
  final code = await process.exitCode;
  if (code != 0) exit(code);
}
