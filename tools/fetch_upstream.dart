/// Fetches the pinned VS Code sources into `upstream/`, and those of packages that
/// it uses into `upstream_packages/`.
///
/// Usage: dart run tools/fetch_upstream.dart
library;

import 'dart:convert';
import 'dart:io';

typedef _Pin = Map<String, Object?>;

Future<void> main() async {
  final pin = jsonDecode(File('port/upstream.json').readAsStringSync()) as _Pin;
  await _fetch(pin, into: 'upstream', name: 'VS Code');
  final packages = pin['packages']! as Map<String, Object?>;
  for (final MapEntry(key: name, value: pin) in packages.entries) {
    await _fetch(pin! as _Pin, into: 'upstream_packages/$name', name: name);
  }

  // The comparison has to run what the release of VS Code has.
  final [wanted, compared] = [
    for (final path in ['upstream/package.json', 'parity/package.json'])
      _versionsOf(path)['vscode-oniguruma'],
  ];
  if (wanted != compared) {
    stderr.writeln(
      'VS Code has vscode-oniguruma $wanted, parity/package.json $compared.',
    );
    exit(1);
  }
}

Map<String, Object?> _versionsOf(String path) {
  final package = jsonDecode(File(path).readAsStringSync()) as _Pin;
  return {
    for (final kind in ['dependencies', 'devDependencies'])
      ...?package[kind] as Map<String, Object?>?,
  };
}

Future<void> _fetch(
  _Pin pin, {
  required String into,
  required String name,
}) async {
  final {
    'repository': repository as String,
    'commit': commit as String,
    'version': version as String,
  } = pin;
  // Whole folders, or only some files of a repository that is large.
  final sparse = switch (pin) {
    {'files': final List<Object?> files} => [
      '--no-cone',
      for (final file in files) '/$file',
    ],
    _ => (pin['paths']! as List<Object?>).cast<String>(),
  };
  final git = ['-C', into];
  final isNew = !Directory('$into/.git').existsSync();
  if (isNew) {
    Directory(into).createSync(recursive: true);
    await _run([...git, 'init', '--quiet']);
    await _run([...git, 'remote', 'add', 'origin', repository]);
  }
  await _run([...git, 'sparse-checkout', 'set', ...sparse]);
  if (isNew) {
    const options = ['--quiet', '--depth=1', '--filter=blob:none'];
    await _run([...git, 'fetch', ...options, 'origin', commit]);
    await _run([...git, 'checkout', '--quiet', '--detach', commit]);
  }

  final head = await Process.run('git', [...git, 'rev-parse', 'HEAD']);
  final actual = (head.stdout as String).trim();
  if (actual != commit) {
    stderr.writeln('$into/ is at $actual, but the pin is $commit.');
    exit(1);
  }
  stdout.writeln('$into/ is $name $version ($commit).');
}

Future<void> _run(List<String> arguments) async {
  final process = await Process.start(
    'git',
    arguments,
    mode: ProcessStartMode.inheritStdio,
  );
  final code = await process.exitCode;
  if (code != 0) exit(code);
}
