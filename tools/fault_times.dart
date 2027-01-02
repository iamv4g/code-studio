/// Writes `tools/fault_times.tsv`, with which `tools/mutate.dart` divides the
/// faults into parts that take about the same time.
///
/// Usage: dart run tools/fault_times.dart RUN
///
/// RUN is the number of a nightly run on GitHub. Reads the logs of its fault jobs
/// with `gh`, also of those that were stopped. Nobody has to do it for CI to pass:
/// a file without a row counts like most others. It is worth it when the slowest
/// part comes near the limit of the job.
library;

import 'dart:convert';
import 'dart:io';

import 'package:code_studio_tools/fault_times.dart';

Future<void> main(List<String> arguments) async {
  if (arguments case [final run] when int.tryParse(run) != null) {
    final jobs = await _ask([
      '--paginate',
      'repos/{owner}/{repo}/actions/runs/$run/jobs?per_page=100',
      '--jq',
      '.jobs[] | select((.name | startswith("faults (")) and '
          '.status == "completed") | .id',
    ]);
    final logs = <String>[];
    for (final job in const LineSplitter().convert(jobs)) {
      logs.add(
        await _ask([
          '--allow-escape-sequences',
          'repos/{owner}/{repo}/actions/jobs/$job/logs',
        ]),
      );
    }
    if (logs.isEmpty) {
      stderr.writeln('The run $run has no fault job that has ended.');
      exit(2);
    }
    File('tools/fault_times.tsv').writeAsStringSync(
      FaultTimes.tableOf(
        logs,
        source: 'From ${logs.length} parts of the nightly run $run.',
      ),
    );
  } else {
    stderr.writeln('Usage: dart run tools/fault_times.dart RUN');
    exit(64);
  }
}

Future<String> _ask(List<String> arguments) async {
  final result = await Process.run('gh', [
    'api',
    ...arguments,
  ], stdoutEncoding: utf8);
  if (result.exitCode != 0) {
    stderr.write(result.stderr);
    exit(2);
  }
  return result.stdout as String;
}
