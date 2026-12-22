/// Compares the Dart port with the original TypeScript on generated inputs.
///
/// Usage: dart run parity/bin/parity.dart [--seed=N] [--cases=N]
///
/// The number of inputs per scenario defaults to `port/gates.json`. Needs
/// `upstream/` and `npm ci --prefix parity`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:code_studio_parity/compare.dart';
import 'package:code_studio_parity/scenario.dart';
import 'package:code_studio_parity/scenarios.dart';

Future<void> main(List<String> arguments) async {
  final gates = jsonDecode(
    File('port/gates.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final gate = gates['parity']! as Map<String, Object?>;
  var seed = 1;
  var count = gate['casesPerScenario']! as int;
  for (final argument in arguments) {
    switch (argument.split('=')) {
      case ['--seed', final value]:
        seed = int.parse(value);
      case ['--cases', final value]:
        count = int.parse(value);
      default:
        stderr.writeln('Unknown argument $argument');
        exit(64);
    }
  }

  final build = Directory('parity/build')..createSync(recursive: true);
  final rng = Rng(seed);
  final cases = <String, Object?>{
    for (final scenario in scenarios)
      scenario.name: [for (var i = 0; i < count; i++) scenario.generate(rng)],
  };
  final casesFile = File('${build.path}/cases.json')
    ..writeAsStringSync(jsonEncode(cases));

  await Future.wait([
    _run('parity/node_modules/.bin/esbuild', [
      'parity/upstream/main.ts',
      '--bundle',
      '--platform=node',
      '--format=esm',
      '--log-level=warning',
      '--tsconfig-raw={"compilerOptions":{"experimentalDecorators":true,'
          '"useDefineForClassFields":false}}',
      '--outfile=${build.path}/upstream.mjs',
    ]),
    _run('dart', [
      'compile',
      'js',
      '-O1',
      '-o',
      '${build.path}/port.js',
      'parity/web/main.dart',
    ]),
  ]);
  final expectedPath = '${build.path}/upstream.json';
  final webPath = '${build.path}/web.json';
  await Future.wait([
    _run('node', ['${build.path}/upstream.mjs', casesFile.path, expectedPath]),
    _run('node', [
      'parity/web/run.mjs',
      '${build.path}/port.js',
      casesFile.path,
      webPath,
    ]),
  ]);

  final expected = _read(expectedPath);
  // The JSON round trip gives the VM's results the shape of the others.
  final vm = jsonDecode(jsonEncode(runAll(cases))) as Map<String, Object?>;
  var failed = false;
  for (final (platform, actual) in [('VM', vm), ('web', _read(webPath))]) {
    for (final mismatch in compareResults(cases, expected, actual)) {
      failed = true;
      stderr.writeln(
        '${mismatch.scenario} on the $platform differs for '
        '${mismatch.count} inputs. Smallest: ${mismatch.input}\n'
        '  ${mismatch.detail}',
      );
    }
  }
  stdout.writeln(
    '${scenarios.length} scenarios, $count inputs each, seed $seed: '
    '${failed ? 'DIFFERENT' : 'identical to upstream on the VM and the web'}.',
  );
  if (failed) exit(1);
}

Map<String, Object?> _read(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;

Future<void> _run(String executable, List<String> arguments) async {
  final result = await Process.run(executable, arguments);
  if (result.exitCode != 0) {
    stderr.writeln('$executable failed:\n${result.stdout}${result.stderr}');
    exit(2);
  }
}
