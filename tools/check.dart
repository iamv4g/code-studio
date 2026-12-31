/// Runs the fast checks of CI. A change to a port also needs the gates in
/// `port/README.md`.
///
/// Usage: dart run tools/check.dart [static|vm|web|flutter]
///
/// Without an argument it runs all groups.
library;

import 'dart:io';

import 'package:code_studio_tools/web_tests.dart';
import 'package:code_studio_tools/windows.dart';

typedef _Step = ({String name, String directory, List<String> command});

const _kFonacoOnChrome = 'fonaco on Chrome';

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
    (
      name: 'overrides that the VM mixes up',
      directory: '.',
      command: ['dart', 'run', 'tools/check_shared_overrides.dart'],
    ),
    (
      name: 'version of packs',
      directory: '.',
      command: ['dart', 'run', 'tools/pack_version.dart', '--check'],
    ),
  ],
  'vm': [
    (
      name: 'donaco on the VM',
      directory: 'packages/donaco',
      command: ['dart', 'test'],
    ),
    (
      name: 'dextmate on the VM',
      directory: 'packages/dextmate',
      command: ['dart', 'test'],
    ),
    (
      name: 'avide_textmate on the VM',
      directory: 'packages/avide_textmate',
      command: ['dart', 'test'],
    ),
    (
      name: 'tables of Unicode',
      directory: '.',
      command: ['dart', 'run', 'tools/unicode_tables.dart', '--check'],
    ),
    (
      name: 'order of the characters',
      directory: '.',
      command: ['dart', 'run', 'tools/collation_table.dart', '--check'],
    ),
  ],
  'web': [
    (
      name: 'donaco on Chrome',
      directory: 'packages/donaco',
      command: ['dart', 'test', '--platform=chrome'],
    ),
    (
      name: 'dextmate on Chrome',
      directory: 'packages/dextmate',
      command: ['dart', 'test', '--platform=chrome'],
    ),
    (
      name: 'avide_textmate on Chrome',
      directory: 'packages/avide_textmate',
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
      name: 'example of fonaco',
      directory: 'packages/fonaco/example',
      command: ['flutter', 'test', '--no-pub'],
    ),
    (
      // With the files that are for the web, see `webTestsOf`.
      name: _kFonacoOnChrome,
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
  // so that parallel steps do not mix. Those with `flutter` come after the
  // others: the tool now and then deletes the file with its version and writes it
  // again, and a `dart` that starts in that moment does not find the Flutter SDK.
  final steps = [for (final group in selected) ..._groups[group]!];
  final results = [
    for (final withFlutter in [false, true])
      ...await [
        for (final step in steps)
          if ((step.command.first == 'flutter') == withFlutter) _run(step),
      ].wait,
  ];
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
  final result = await Process.run(programOf(step.command.first), [
    ...step.command.sublist(1),
    if (step.name == _kFonacoOnChrome) ...webTestsOf(Directory(step.directory)),
  ], workingDirectory: step.directory);
  final seconds = (watch.elapsedMilliseconds / 1000).toStringAsFixed(1);
  stdout.writeln(
    '\n== ${step.name} (${seconds}s)\n${result.stdout}${result.stderr}',
  );
  return (name: step.name, passed: result.exitCode == 0);
}
