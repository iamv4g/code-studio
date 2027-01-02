/// Compares the Dart port with the original TypeScript on generated inputs.
///
/// Usage: dart run parity/bin/parity.dart [--seed=N] [--cases=N] [--part=I/N]
///     [--keep | --upstream-only]
///
/// The number of inputs per scenario defaults to `port/gates.json`. Needs
/// `upstream/` and `npm ci --prefix parity`.
///
/// More than 20000 inputs are compared in rounds, each with files in place of
/// those of the one before: for 200000 they would take about 30 GB together,
/// more than the machines of the CI have.
///
/// With `--part` it compares only one of N parts of the inputs, for CI, which
/// compares the parts side by side.
///
/// When all results are identical it removes the inputs and the results, which
/// take up to 8 GB; with `--keep` they stay, for `tools/mutate.dart`. When some
/// differ they stay as well.
///
/// When Node has another version of Unicode than the tables of the port, the inputs
/// have others for the characters on which the two do not agree, and it says so.
///
/// With `--upstream-only` it stores the inputs and the upstream results for
/// `tools/mutate.dart` and compares nothing.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:code_studio_parity/batches.dart';
import 'package:code_studio_parity/compare.dart';
import 'package:code_studio_parity/esbuild.dart';
import 'package:code_studio_parity/scenario.dart';
import 'package:code_studio_parity/scenarios.dart';
import 'package:code_studio_parity/unicode_versions.dart';

/// The most inputs per scenario that are in the files at once.
const _roundSize = 20000;

Future<void> main(List<String> arguments) async {
  final gates = jsonDecode(
    File('port/gates.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final gate = gates['parity']! as Map<String, Object?>;
  var seed = 1;
  var count = gate['casesPerScenario']! as int;
  var part = const Part.whole();
  var upstreamOnly = false;
  var keep = false;
  for (final argument in arguments) {
    switch (argument.split('=')) {
      case ['--seed', final value]:
        seed = int.parse(value);
      case ['--cases', final value]:
        count = int.parse(value);
      case ['--part', final value]:
        part = Part.parse(value);
      case ['--upstream-only']:
        upstreamOnly = true;
      case ['--keep']:
        keep = true;
      default:
        stderr.writeln('Unknown argument $argument');
        exit(64);
    }
  }

  if ((part.count - 1) * batchSize >= count) {
    // It would have no inputs and still be called identical.
    stderr.writeln('$count inputs are too few for ${part.count} parts.');
    exit(64);
  }

  final leftOut = await findOtherCharacters();
  final build = Directory('parity/build')..createSync(recursive: true);
  await Future.wait([
    _run(esbuild, [
      'parity/upstream/main.ts',
      '--bundle',
      '--platform=node',
      '--format=esm',
      // Each finds its wasm beside itself.
      '--external:@vscode/diff',
      '--external:vscode-oniguruma',
      '--alias:sinon=./parity/upstream/sinonStandIn.ts',
      // Nobody sees it. One names the font of the icons, which is not in the sources.
      '--loader:.css=empty',
      '--log-level=warning',
      '--tsconfig-raw={"compilerOptions":{"experimentalDecorators":true,'
          '"useDefineForClassFields":false}}',
      '--outfile=${build.path}/upstream.mjs',
    ]),
    if (!upstreamOnly)
      _run('dart', [
        'compile',
        'js',
        '-O1',
        '-o',
        '${build.path}/port.js',
        'parity/web/main.dart',
      ]),
  ]);
  final casesPath = '${build.path}/cases.jsonl';
  final expectedPath = '${build.path}/upstream.jsonl';
  final webPath = '${build.path}/web.jsonl';
  // Outside of the rounds, so that each goes on where the one before ended.
  final sequences = [
    for (final scenario in scenarios)
      (scenario, Rng.forScenario(seed, scenario.name)),
  ];

  Future<void> runUpstream(int count, {bool withWeb = false}) async {
    writeBatches(
      casesPath,
      generateBatches(sequences, count, part: part, leftOut: leftOut),
    );
    await Future.wait([
      _run('node', ['${build.path}/upstream.mjs', casesPath, expectedPath]),
      if (withWeb)
        _run('node', [
          'parity/web/run.mjs',
          '${build.path}/port.js',
          casesPath,
          webPath,
        ]),
    ]);
  }

  if (upstreamOnly) {
    // All in one round, because `tools/mutate.dart` reads the files.
    await runUpstream(count);
    stdout.writeln(
      '${scenarios.length} scenarios, $count inputs each, seed $seed: stored '
      'the upstream results, compared nothing.',
    );
    return;
  }

  final onVm = <Mismatch>[];
  final onWeb = <Mismatch>[];
  for (var done = 0; done < count; done += _roundSize) {
    await runUpstream(math.min(_roundSize, count - done), withWeb: true);
    await for (final [cases, expected, web] in readBatches([
      casesPath,
      expectedPath,
      webPath,
    ])) {
      // The JSON round trip gives the VM's results the shape of the others.
      final vm = jsonDecode(jsonEncode(runAll(cases))) as Map<String, Object?>;
      onVm.addAll(compareResults(cases, expected, vm));
      onWeb.addAll(compareResults(cases, expected, web));
    }
  }
  var failed = false;
  for (final (platform, mismatches) in [('VM', onVm), ('web', onWeb)]) {
    for (final mismatch in mergeMismatches(mismatches)) {
      failed = true;
      stderr.writeln(
        '${mismatch.scenario} on the $platform differs for '
        '${mismatch.count} inputs. Smallest: ${mismatch.input}\n'
        '  ${mismatch.detail}',
      );
    }
  }
  stdout.writeln(
    '${scenarios.length} scenarios, $count inputs each, seed $seed, '
    'part $part: '
    '${failed ? 'DIFFERENT' : 'identical to upstream on the VM and the web'}.',
  );
  if (failed) exit(1);
  if (!keep) {
    for (final path in [casesPath, expectedPath, webPath]) {
      File(path).deleteSync();
    }
  }
}

Future<void> _run(String executable, List<String> arguments) async {
  final result = await Process.run(executable, arguments);
  if (result.exitCode != 0) {
    stderr.writeln('$executable failed:\n${result.stdout}${result.stderr}');
    exit(2);
  }
}
