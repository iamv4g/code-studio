/// Runs the fast checks of CI. A change to a port also needs the gates in
/// `port/README.md`.
///
/// Usage: dart run tools/check.dart [static|vm|web|flutter]
///
/// Without an argument it runs all groups.
library;

import 'dart:io';

typedef _Step = ({String name, String directory, List<String> command});

const _groups = <String, List<_Step>>{
  'static': [
    (
      name: 'format',
      directory: '.',
      command: [
        'dart',
        'format',
        '--output=none',
        '--set-exit-if-changed',
        'packages',
        'parity',
        'tools',
      ],
    ),
    (
      name: 'analyze',
      directory: '.',
      command: [
        'dart',
        'analyze',
        '--fatal-infos',
        'packages',
        'parity',
        'tools',
      ],
    ),
    (name: 'tools', directory: 'tools', command: ['dart', 'test']),
    (name: 'parity tool', directory: 'parity', command: ['dart', 'test']),
    (
      name: 'port',
      directory: '.',
      command: ['dart', 'run', 'tools/check_port.dart'],
    ),
  ],
  'vm': [
    (
      name: 'donaco on the VM',
      directory: 'packages/donaco',
      command: ['dart', 'test'],
    ),
  ],
  'web': [
    (
      name: 'donaco on Chrome',
      directory: 'packages/donaco',
      command: ['dart', 'test', '--platform=chrome'],
    ),
  ],
  'flutter': [
    (
      name: 'fonaco',
      directory: 'packages/fonaco',
      command: ['flutter', 'test', '--no-pub'],
    ),
    (
      name: 'fonaco on Chrome',
      directory: 'packages/fonaco',
      command: ['flutter', 'test', '--no-pub', '--platform=chrome'],
    ),
  ],
};

Future<void> main(List<String> arguments) async {
  final selected = arguments.isEmpty ? _groups.keys.toList() : arguments;
  for (final group in selected) {
    if (!_groups.containsKey(group)) {
      stderr.writeln('Unknown group "$group"; use ${_groups.keys.join(', ')}.');
      exit(64);
    }
  }
  // The steps do not depend on each other. Each prints its output at the end,
  // so that parallel steps do not mix.
  final results = await Future.wait([
    for (final group in selected)
      for (final step in _groups[group]!) _run(step),
  ]);
  final failed = [
    for (final (:name, :passed) in results)
      if (!passed) name,
  ];
  if (failed.isEmpty) {
    stdout.writeln('\nAll checks passed.');
  } else {
    stderr.writeln('\nFailed: ${failed.join(', ')}');
    exit(1);
  }
}

Future<({String name, bool passed})> _run(_Step step) async {
  final watch = Stopwatch()..start();
  final result = await Process.run(
    step.command.first,
    step.command.sublist(1),
    workingDirectory: step.directory,
  );
  final seconds = (watch.elapsedMilliseconds / 1000).toStringAsFixed(1);
  stdout.writeln(
    '\n== ${step.name} (${seconds}s)\n${result.stdout}${result.stderr}',
  );
  return (name: step.name, passed: result.exitCode == 0);
}
