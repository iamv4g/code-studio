/// Puts small faults into ported files and checks that something notices.
///
/// Each fault is tried against stored upstream results, first a few and then,
/// if those agree, all of them after the tests of the file's ledger row. The
/// order is by cost. A file of our own, which has no row, is tried with the test
/// at the same place under `test/`. A fault nothing notices is a survivor: add a test, or explain in `port/ledger/equivalent_mutants.tsv`
/// why it cannot change the behavior.
///
/// Usage: dart run tools/mutate.dart [--changed=GIT_REF | FILE...]
///
/// Without an argument it tries every file of `donaco`. Run
/// `dart run parity/bin/parity.dart` first; it stores the upstream results.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:code_studio_tools/ledger.dart';
import 'package:code_studio_tools/mutants.dart';

enum _Outcome { tests, parity, timeout, invalid, survived }

/// The limit for one run of the unchanged file.
const _baselineLimit = Duration(minutes: 5);

/// The shortest limit for one run with a fault.
const _minimumLimit = Duration(seconds: 20);

/// The memory for the objects of one run, in megabytes.
///
/// A fault can make a loop without an end that collects results. Without a
/// limit it takes more than a gigabyte each second, until the machine has none
/// left. The unchanged files need about 400.
const _heapLimit = 1024;

/// A pair of files with inputs and their upstream results.
typedef _Stored = ({String cases, String results});

Future<void> main(List<String> arguments) async {
  final ported = [
    for (final unit in parseUnits(
      File('port/ledger/units.tsv').readAsStringSync(),
    ))
      if (unit.dart.startsWith('packages/donaco/')) unit,
  ];
  final units = [
    ...ported,
    ...ownUnits(ported, [
      for (final entity in Directory(
        'packages/donaco',
      ).listSync(recursive: true))
        if (entity is File) entity.path,
    ]),
  ];
  final selected = switch (arguments) {
    [] => units,
    [final argument] when argument.startsWith('--changed=') => _changed(
      units,
      argument.substring('--changed='.length),
    ),
    _ => [
      for (final path in arguments)
        units.firstWhere(
          (unit) => unit.dart == path,
          orElse: () => throw ArgumentError('$path is not a file of donaco'),
        ),
    ],
  };
  if (selected.isEmpty) {
    stdout.writeln('No ported file to mutate.');
    return;
  }
  final all = (
    cases: File('parity/build/cases.jsonl').absolute.path,
    results: File('parity/build/upstream.jsonl').absolute.path,
  );
  if (!File(all.cases).existsSync() || !File(all.results).existsSync()) {
    stderr.writeln('Run `dart run parity/bin/parity.dart` first.');
    exit(2);
  }
  final gates = jsonDecode(
    File('port/gates.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final allowed =
      (gates['mutation']!
              as Map<String, Object?>)['maximumUnexplainedSurvivors']!
          as int;
  final explained = _readExplained();

  final temp = Directory.systemTemp.createTempSync('mutate');
  var unexplained = 0;
  try {
    // Reading everything takes longer than most faults survive.
    final quick = (
      cases: await _writeFirst(all.cases, '${temp.path}/cases.jsonl'),
      results: await _writeFirst(all.results, '${temp.path}/results.jsonl'),
    );
    // Half of the cores, so that the machine stays usable.
    final workers = [
      for (var i = 0; i < max(1, Platform.numberOfProcessors ~/ 2); i++)
        _Worker('${temp.path}/$i', quick, all),
    ];
    for (final unit in selected) {
      unexplained += await _mutate(unit, workers, explained);
    }
  } finally {
    temp.deleteSync(recursive: true);
  }
  if (unexplained > allowed) {
    stderr.writeln('$unexplained unexplained survivors, $allowed allowed.');
    exit(1);
  }
}

/// Copies the first batch of each scenario to [target].
Future<String> _writeFirst(String source, String target) async {
  final scenarios = <String>{};
  final lines = File(source)
      .openRead()
      .transform(utf8.decoder)
      .transform(const LineSplitter());
  final first = [
    await for (final line in lines)
      // A line starts with the name of its scenario: `{"range":[`.
      if (scenarios.add(line.substring(0, line.indexOf(':')))) '$line\n',
  ];
  File(target).writeAsStringSync(first.join());
  return target;
}

Future<int> _mutate(
  Unit unit,
  List<_Worker> workers,
  Set<(String, String)> explained,
) async {
  final source = File(unit.dart).readAsStringSync();
  final mutants = createMutants(source);
  // Without this, a broken setup would look like perfect tests.
  final baseline = await workers.first.attempt(
    unit,
    source,
    limit: _baselineLimit,
  );
  if (baseline != _Outcome.survived) {
    stderr.writeln('${unit.dart}: the unchanged file fails ($baseline).');
    exit(2);
  }

  // A fault that ends in a loop counts as found. A run that is only slow, as
  // when all workers are busy, must not.
  final slowest = workers.first.slowest * 4;
  final limit = slowest > _minimumLimit ? slowest : _minimumLimit;

  final outcomes = <Mutant, _Outcome>{};
  final queue = mutants.reversed.toList();
  await Future.wait([
    for (final worker in workers)
      () async {
        while (queue.isNotEmpty) {
          final mutant = queue.removeLast();
          outcomes[mutant] = await worker.attempt(
            unit,
            mutant.apply(source),
            limit: limit,
          );
        }
        worker.restore(unit, source);
      }(),
  ]);

  int count(_Outcome outcome) =>
      outcomes.values.where((value) => value == outcome).length;
  final survivors = [
    for (final mutant in mutants)
      if (outcomes[mutant] == _Outcome.survived) mutant,
  ];
  final open = [
    for (final mutant in survivors)
      if (!explained.contains((unit.dart, mutant.id))) mutant,
  ];
  stdout.writeln(
    '${unit.dart}: ${mutants.length} faults, ${count(_Outcome.parity)} found '
    'by parity, ${count(_Outcome.tests)} only by tests, '
    '${count(_Outcome.timeout)} timed out, ${count(_Outcome.invalid)} did not '
    'compile, ${survivors.length} survived (${open.length} unexplained).',
  );
  for (final mutant in mutants) {
    if (outcomes[mutant] == _Outcome.timeout) {
      stdout.writeln('  timed out: ${unit.dart}:${mutant.line} ${mutant.id}');
    }
  }
  for (final mutant in open) {
    stdout.writeln('  survived: ${unit.dart}:${mutant.line} ${mutant.id}');
  }
  return open.length;
}

/// A copy of the packages in which one fault at a time is tried.
class _Worker {
  _Worker(this.root, this.quick, this.all) {
    for (final directory in ['packages/donaco', 'parity/lib', 'parity/bin']) {
      for (final entity in Directory(directory).listSync(recursive: true)) {
        if (entity is File) {
          final target = File('$root/${entity.path}');
          target.parent.createSync(recursive: true);
          entity.copySync(target.path);
        }
      }
    }
    Directory('$root/.dart_tool').createSync();
    File('.dart_tool/package_config.json')
        .copySync('$root/.dart_tool/package_config.json');
  }

  final String root;
  final _Stored quick;
  final _Stored all;

  /// The longest run of the last [attempt].
  Duration slowest = Duration.zero;

  late Duration _limit;

  void restore(Unit unit, String source) =>
      File('$root/${unit.dart}').writeAsStringSync(source);

  Future<_Outcome> attempt(
    Unit unit,
    String source, {
    required Duration limit,
  }) async {
    _limit = limit;
    slowest = Duration.zero;
    restore(unit, source);
    final early = await _replay(quick);
    if (early != null) return early;
    for (final test in unit.testPaths) {
      final failure = await _run([test], _Outcome.tests);
      if (failure != null) return failure;
    }
    return await _replay(all) ?? _Outcome.survived;
  }

  Future<_Outcome?> _replay(_Stored stored) => _run([
    'parity/bin/replay.dart',
    stored.cases,
    stored.results,
  ], _Outcome.parity);

  Future<_Outcome?> _run(List<String> arguments, _Outcome onFailure) async {
    final watch = Stopwatch()..start();
    final process = await Process.start('dart', [
      '--old_gen_heap_size=$_heapLimit',
      '--packages=.dart_tool/package_config.json',
      ...arguments,
    ], workingDirectory: root);
    final output = Future.wait([
      process.stdout.drain<void>(),
      process.stderr.drain<void>(),
    ]);
    var timedOut = false;
    final code = await process.exitCode.timeout(
      _limit,
      onTimeout: () {
        timedOut = true;
        process.kill(ProcessSignal.sigkill);
        return process.exitCode;
      },
    );
    await output;
    if (watch.elapsed > slowest) slowest = watch.elapsed;
    if (timedOut) return _Outcome.timeout;
    // The VM's exit code for a compile error.
    if (code == 254) return _Outcome.invalid;
    return code == 0 ? null : onFailure;
  }
}

List<Unit> _changed(List<Unit> units, String reference) {
  final diff = Process.runSync('git', ['diff', '--name-only', reference]);
  if (diff.exitCode != 0) {
    stderr.write(diff.stderr);
    exit(2);
  }
  final paths = (diff.stdout as String).split('\n').toSet();
  return [
    for (final unit in units)
      if (paths.contains(unit.dart) || unit.testPaths.any(paths.contains)) unit,
  ];
}

Set<(String, String)> _readExplained() {
  final lines = File('port/ledger/equivalent_mutants.tsv')
      .readAsLinesSync()
      .skip(1)
      .where((line) => line.isNotEmpty);
  return {
    for (final line in lines)
      switch (line.split('\t')) {
        [final file, final id, final reason] when reason.trim().isNotEmpty => (
          file,
          id,
        ),
        _ => throw FormatException('Expected file, fault and reason', line),
      },
  };
}
