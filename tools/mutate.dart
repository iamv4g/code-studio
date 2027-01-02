/// Puts small faults into ported files and checks that something notices.
///
/// Each fault is tried against stored upstream results, first a few and then,
/// if those agree, all of them after the tests of the file's ledger row. The
/// order is by cost, so that the tests can come first with `--called`. A file of
/// our own, which has no row, is tried with the test at the same place under
/// `test/`. A file of `dextmate` is tried only with the scenarios for that package.
/// A file of `avide_textmate` is tried only with its tests, and one of `fonaco`
/// too, by `flutter test`, because no scenario and no test of `donaco` reaches
/// them. A fault nothing notices is a survivor: add a test, or explain in
/// `port/ledger/equivalent_mutants.tsv` why it cannot change the behavior.
///
/// Usage: dart run tools/mutate.dart [--plan | --part=I/N] [--record=FILE]
///     [--caught=DIRECTORY [--round=NAME]] [--earlier=DIRECTORY]
///     [--changed=GIT_REF | --only=FILE | FILE...] [--called]
///     [--hanging=FILE] [--proven=FILE] [--measure=FILE | --measured=FILE]
///
/// Without a file it tries every file of the packages. With `--part` it
/// tries only one of N pieces of the list of faults, which take about the same
/// time by `tools/fault_times.tsv`, for CI, which tries the parts side by side. Run
/// `dart run parity/bin/parity.dart --upstream-only` first, which stores the
/// upstream results, or compare with `--keep`.
///
/// With `--plan` it tries nothing and prints the parts that the faults need, as
/// a JSON list for the matrix of a workflow: `["1/2","2/2"]`.
///
/// With `--record` it writes a line into FILE for each fault that it tried, or
/// planned. `tools/faults_gate.sh` compares the lines of the parts with those of
/// the plan.
///
/// With `--changed` it tries only what a pull request may have changed: the
/// faults in members with a changed line, all faults of a file from whose tests
/// something was removed, and those that lost their row in
/// `equivalent_mutants.tsv`. It leaves out the faults that have a row there. The
/// nightly run tries all faults, also those with a row, and prints each of these
/// that does not survive: its row is wrong.
///
/// With `--only` it tries the faults in FILE, which `--record` of a plan wrote.
///
/// With `--caught` it writes what caught each fault into a file in DIRECTORY, and
/// with `--plan` the state of all that can catch one. A later plan reads them
/// with `--earlier` and leaves out the faults that were caught before and need no
/// other try; `tools/lib/caught.dart` says when. It writes those into the
/// directory of `--caught` again, for the round after it and for
/// `tools/faults_gate.sh`. The NAME of the round stands beside each fault.
///
/// With `--called`, as in the nightly run, it tries a fault in the body of a
/// function only with the inputs of the scenarios that call this function, see
/// `tools/lib/reach.dart`. If none does, only the tests can notice the fault, as
/// without the option. A fault outside of a body is tried with all scenarios, and
/// before them with the tests of the file when those take less time.
///
/// With `--hanging` it writes a line into FILE for each fault with which a scenario
/// hung, and with `--proven` it reads those of an earlier run: such a fault is first
/// tried with this scenario alone and a short limit, see `tools/lib/hanging.dart`.
///
/// With `--measure` it tries no fault. It runs all stored inputs, as each run does
/// before the first fault, and writes what it found into FILE. Other runs for the
/// same commit, with the same stored inputs, take that with `--measured` in place of
/// their own, see `tools/lib/stored_inputs.dart`. They work with `--called` and without.
///
/// Only one run at a time works in all worktrees of the repository, others wait
/// for it: together they would only make each other slow.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:code_studio_tools/caught.dart';
import 'package:code_studio_tools/fault_times.dart';
import 'package:code_studio_tools/hanging.dart';
import 'package:code_studio_tools/imports.dart';
import 'package:code_studio_tools/ledger.dart';
import 'package:code_studio_tools/mutants.dart';
import 'package:code_studio_tools/process_tree.dart';
import 'package:code_studio_tools/reach.dart';
import 'package:code_studio_tools/repository.dart';
import 'package:code_studio_tools/stored_inputs.dart';
import 'package:code_studio_tools/test_report.dart';

enum _Outcome { tests, parity, timeout, invalid, survived }

/// The limit for each step with the unchanged files.
///
/// It only ends a run that hangs, so it is far from what a step takes. In CI all
/// stored inputs took 195 seconds with 69 scenarios, and with 71 more than 300 on
/// a slow machine. Each new scenario adds to it. A longer limit would leave a job
/// of 45 minutes no time for faults.
const _baselineLimit = Duration(minutes: 20);

/// The same for all stored inputs in a job that does nothing else, and when they have
/// to show that a fault was noticed rightly.
const _measureLimit = Duration(minutes: 45);

/// The shortest limit for one step with a fault.
const _minimumLimit = Duration(seconds: 20);

/// The memory for the objects of one run, in megabytes.
///
/// A fault can make a loop without an end that collects results. Without a
/// limit it takes more than a gigabyte each second, until the machine has none
/// left. The unchanged files need about 400.
const _heapLimit = 1024;

/// Its tests need the engine of Flutter.
const _flutterPackage = 'packages/fonaco/';

bool _needsFlutter(Unit unit) => unit.dart.startsWith(_flutterPackage);

/// The scenarios that run the file of [unit]. Null if any may.
///
/// The packages do not use each other, so that the many scenarios of `donaco`
/// would only take time for a file of `dextmate`. None has `avide_textmate`, which
/// joins the two.
Set<String>? _scenariosOf(Unit unit) => switch (unit.dart.split('/')) {
  ['packages', 'dextmate', ...] => _dextmateScenarios,
  ['packages', 'avide_textmate', ...] => const {},
  _ => null,
};

const _dextmateScenarios = {
  'regex',
  'regexScanner',
  'regexSyntax',
  'textmateColors',
  'textmateLines',
  'textmatePlist',
  'textmateTheme',
};

/// A pair of files with inputs and their upstream results.
typedef _Stored = ({String cases, String results});

Future<void> main(List<String> allArguments) async {
  const planOption = '--plan';
  final arguments = [...allArguments];
  final planOnly = arguments.remove(planOption);
  final onlyCalling = arguments.remove('--called');
  String? take(String option) {
    final start = '--$option=';
    final value = arguments
        .where((argument) => argument.startsWith(start))
        .firstOrNull
        ?.substring(start.length);
    arguments.removeWhere((argument) => argument.startsWith(start));
    return value;
  }

  final part = Part.parse(take('part') ?? '1/1');
  final record = switch (take('record')) {
    final path? => File(path),
    null => null,
  };
  final caught = switch (take('caught')) {
    final path? => Directory(path)..createSync(recursive: true),
    null => null,
  };
  final earlier = take('earlier');
  final round = take('round') ?? '';
  final only = switch (take('only')) {
    final path? => File(path).readAsLinesSync().toSet(),
    null => null,
  };
  final change = switch (take('changed')) {
    final reference? => _Change(reference),
    null => null,
  };
  final hanging = switch (take('hanging')) {
    final path? => File(path),
    null => null,
  };
  final provenBefore = take('proven');
  final measure = take('measure');
  final measuredBefore = take('measured');
  if (measure != null && measuredBefore != null) {
    stderr.writeln('--measure or --measured');
    exit(64);
  }
  for (final argument in arguments) {
    if (argument.startsWith('--')) {
      stderr.writeln('Unknown argument $argument');
      exit(64);
    }
  }
  record?.writeAsStringSync('');
  String lineOf(Unit unit, Mutant mutant) => '${unit.dart}\t${mutant.id}';
  void write(Unit unit, Iterable<Mutant> mutants) => record?.writeAsStringSync(
    [for (final mutant in mutants) '${lineOf(unit, mutant)}\n'].join(),
    mode: .append,
  );
  final units = unitsOfFiles(
    parseUnits(File('port/ledger/units.tsv').readAsStringSync()),
    [for (final file in dartFiles('packages')) file.path],
    parseOtherTests(File('port/ledger/other_tests.tsv').readAsStringSync()),
  );
  final selected = switch (arguments) {
    _ when change != null => units.where(change.concerns).toList(),
    [] => units,
    _ => [
      for (final path in arguments)
        units.firstWhere(
          (unit) => unit.dart == path,
          orElse: () =>
              throw ArgumentError('$path is no file with a row or a test'),
        ),
    ],
  };
  final explained = parseExplainedMutants(
    File('port/ledger/equivalent_mutants.tsv').readAsStringSync(),
  ).toSet();
  var faults = [
    for (final unit in selected)
      for (final mutant in _faultsOf(unit, explained, change: change))
        if (only == null || only.contains(lineOf(unit, mutant))) (unit, mutant),
  ];
  if (only != null && faults.length != only.length) {
    stderr.writeln('Found ${faults.length} of ${only.length} faults.');
    exit(2);
  }
  if (planOnly) {
    if (caught != null) {
      faults = await _withoutCaught(faults, units, caught, earlier: earlier);
    }
    for (final (unit, mutant) in faults) {
      write(unit, [mutant]);
    }
    final parts = Part.forFaults(faults.length);
    stdout.writeln(jsonEncode([for (final part in parts) '$part']));
    return;
  }
  if (selected.isEmpty) {
    stdout.writeln('No ported file to mutate.');
    return;
  }
  final all = _findStored();
  if (measure != null) return await _measure(all, File(measure));
  final measured = measuredBefore == null
      ? null
      : _readMeasured(File(measuredBefore), all);
  final gates = jsonDecode(
    File('port/gates.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final allowed =
      (gates['mutation']!
              as Map<String, Object?>)['maximumUnexplainedSurvivors']!
          as int;

  // A part gets neighbors, not each Nth fault: each file starts with a run of its
  // tests without a fault, and each part repeats it.
  final times = FaultTimes.parse(
    File('tools/fault_times.tsv').readAsStringSync(),
  );
  final chosen = part.of(
    faults,
    cost: ((Unit, Mutant) fault) => times.secondsFor(
      fault.$1.dart,
      hasRow: explained.contains((fault.$1.dart, fault.$2.id)),
    ),
  );
  // A run that is stopped says so what it has not tried.
  final counts = <String, int>{};
  for (final (unit, _) in chosen) {
    counts.update(unit.dart, (count) => count + 1, ifAbsent: () => 1);
  }
  stdout.writeln(
    'Part $part has ${chosen.length} faults in ${counts.length} files:',
  );
  counts.forEach((file, count) => stdout.writeln('  $count in $file'));

  final lock = await _waitForTurn();
  final temp = Directory.systemTemp.createTempSync('mutate');
  final caughtHere = caught == null
      ? null
      : File('${caught.path}/caught-${part.number}.tsv');
  caughtHere?.writeAsStringSync('');
  hanging?.writeAsStringSync('');
  var fromList = 0;
  var unexplained = 0;
  try {
    // Reading everything takes longer than most faults survive.
    final quick = (
      cases: await _writeFirst(all.cases, '${temp.path}/cases.jsonl'),
      results: await _writeFirst(all.results, '${temp.path}/results.jsonl'),
    );
    final proven = provenBefore == null
        ? const <HangingFault>[]
        : HangingFault.parse(
            File(provenBefore).readAsStringSync(),
            files: {for (final unit in selected) unit.dart},
            scenarios: _namesIn(quick.cases),
          );
    final workers = _createWorkers(temp, quick, all);
    // Once for all files with the same scenarios: without a fault it is the same
    // program for each.
    final allInputs = <Set<String>?, _AllInputs>{};
    // Without `--called` each fault is tried with all scenarios of its file.
    final reach = onlyCalling ? measured?.reach : null;
    for (final (unit, _) in chosen) {
      final scenarios = _scenariosOf(unit);
      if (_needsFlutter(unit) ||
          (scenarios?.isEmpty ?? false) ||
          allInputs.containsKey(scenarios)) {
        continue;
      }
      allInputs[scenarios] = measured == null
          ? await _timeAllInputs(
              workers,
              findsReach: onlyCalling,
              scenarios: scenarios,
            )
          // For a part of the scenarios the time is too long, which only makes a
          // fault that hangs take longer.
          : (
              time: measured.time,
              reach: reach,
              proof: StoredInputsProof(
                time: measured.time,
                limitFor: _limitFor,
              ),
            );
    }
    for (final unit in selected) {
      final mutants = [
        for (final (owner, mutant) in chosen)
          if (owner == unit) mutant,
      ];
      final (:open, :tried) = await _mutate(
        unit,
        mutants,
        workers,
        explained,
        allInputs[_scenariosOf(unit)] ??
            (time: Duration.zero, reach: null, proof: null),
        onCaught: (fault) =>
            caughtHere?.writeAsStringSync('$fault\n', mode: .append),
        round: round,
        proven: proven,
        onHanging: (fault) {
          if (fault.isFromList) fromList++;
          hanging?.writeAsStringSync('$fault\n', mode: .append);
        },
      );
      unexplained += open;
      write(unit, tried);
    }
  } on _UnchangedFails catch (error) {
    stderr.writeln(error.message);
    // Nothing that this run says of a fault can be trusted.
    if (hanging != null && hanging.existsSync()) hanging.deleteSync();
    exitCode = 2;
    return;
  } finally {
    temp.deleteSync(recursive: true);
    await lock.close();
  }
  if (provenBefore != null) {
    stdout.writeln(
      '$fromList faults hung with the short limit, as an earlier run has proven '
      'with the long one.',
    );
  }
  if (unexplained > allowed) {
    stderr.writeln('$unexplained unexplained survivors, $allowed allowed.');
    exit(1);
  }
}

/// The stored inputs and their upstream results.
_Stored _findStored() {
  final all = (
    cases: File('parity/build/cases.jsonl').absolute.path,
    results: File('parity/build/upstream.jsonl').absolute.path,
  );
  if (!File(all.cases).existsSync() || !File(all.results).existsSync()) {
    stderr.writeln(
      'Run `dart run parity/bin/parity.dart --upstream-only` first.',
    );
    exit(2);
  }
  return all;
}

/// Those of [faults] that no round before this one caught, or whose code or
/// catcher has changed since.
///
/// The files of the rounds before are in [earlier], if there were any. It writes
/// the others and the state of all catchers into [caught].
Future<List<(Unit, Mutant)>> _withoutCaught(
  List<(Unit, Mutant)> faults,
  List<Unit> units,
  Directory caught, {
  required String? earlier,
}) async {
  final all = _findStored();
  final now = await readCatchers(
    tests: units.expand((unit) => unit.testPaths),
    cases: all.cases,
    results: all.results,
  );
  File('${caught.path}/$statesFile').writeAsStringSync('$now');

  final (faults: known, catchers: then) = readCaughtBefore(
    Directory(earlier ?? ''),
  );
  final sources = <String, String>{};
  final open = <(Unit, Mutant)>[];
  final carried = <CaughtFault>[];
  for (final (unit, mutant) in faults) {
    final source = sources[unit.dart] ??= File(unit.dart).readAsStringSync();
    final fault = known[(unit.dart, mutant.id)];
    if (fault != null &&
        now.hasSame(fault.by, earlier: then) &&
        // The row of the ledger may have lost the test.
        (!Catchers.isTest(fault.by) || unit.testPaths.contains(fault.by)) &&
        fault.code == codeOf(mutant, source)) {
      carried.add(fault);
    } else {
      open.add((unit, mutant));
    }
  }
  File('${caught.path}/caught-earlier.tsv')
      .writeAsStringSync([for (final fault in carried) '$fault\n'].join());
  stderr.writeln(
    'Left out ${carried.length} of ${faults.length} faults, which an earlier '
    'round caught: neither they nor what caught them has changed.',
  );
  return open;
}

/// Waits until no other run works in a worktree of this repository.
///
/// The system releases the lock when the process ends, however it ends.
Future<RandomAccessFile> _waitForTurn() async {
  final git = Process.runSync('git', [
    'rev-parse',
    '--path-format=absolute',
    '--git-common-dir',
  ]);
  if (git.exitCode != 0) {
    stderr.write(git.stderr);
    exit(2);
  }
  final directory = (git.stdout as String).trim();
  final lock = await File('$directory/mutate.lock').open(mode: .append);
  try {
    await lock.lock();
  } on FileSystemException {
    stdout.writeln('Waiting for another run of this tool to end.');
    await lock.lock(.blockingExclusive);
  }
  return lock;
}

/// The names of the scenarios in the file at [path].
Set<String> _namesIn(String path) => {
  for (final line in File(path).readAsLinesSync())
    if (line.startsWith('{"')) line.substring(2, line.indexOf('":')),
};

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

/// The faults to try in the file of [unit], for a [change] only those that it
/// may have an effect on.
///
/// To leave out those with a row loosens nothing: whether one of them is found
/// or survives, it never counts as unexplained, so the verdict is the same. It
/// only comes sooner, because a survivor costs the most: it runs every test file
/// and all stored inputs.
List<Mutant> _faultsOf(
  Unit unit,
  Set<(String, String)> explained, {
  required _Change? change,
}) {
  final source = createMutants(File(unit.dart).readAsStringSync());
  if (change == null) return source;
  final all = change.faultsOf(unit, source);
  final open = withoutExplained(unit.dart, all, explained);
  if (open.length < all.length) {
    // Not to stdout, where `--plan` prints its list.
    stderr.writeln(
      '${unit.dart}: left out ${all.length - open.length} of ${all.length} '
      'faults, which have a row in equivalent_mutants.tsv.',
    );
  }
  return open;
}

/// How long all stored inputs take, and which scenarios call which function if
/// that was asked for.
///
/// What was not measured on this machine has a [proof] to make up for it.
typedef _AllInputs = ({Duration time, Reach? reach, StoredInputsProof? proof});

/// Half of the cores: the VM uses more than one for each run. As many runs as
/// cores took as long for each fault in CI, and twice as long for the first.
final int _workerCount = max(1, Platform.numberOfProcessors ~/ 2);

List<_Worker> _createWorkers(Directory temp, _Stored quick, _Stored all) => [
  for (var i = 0; i < _workerCount; i++) _Worker('${temp.path}/$i', quick, all),
];

/// The commit of the files that are tried. Ends the run if they have changed since.
String _readCommit() {
  final changed = Process.runSync('git', [
    ...['diff', '--name-only', 'HEAD', '--'],
    ...['packages', 'parity'],
  ]);
  if (changed.exitCode != 0 || (changed.stdout as String).isNotEmpty) {
    stderr.writeln(
      'What one run measures for another needs a commit of:\n'
      '${changed.stdout}${changed.stderr}',
    );
    exit(2);
  }
  final result = Process.runSync('git', ['rev-parse', 'HEAD']);
  if (result.exitCode != 0) {
    stderr.write(result.stderr);
    exit(2);
  }
  return (result.stdout as String).trim();
}

/// Runs all stored inputs as before the first fault, and writes into [target] what
/// other runs need of it.
Future<void> _measure(_Stored all, File target) async {
  final lock = await _waitForTurn();
  // Before the workers copy the files, which may change afterwards.
  final commit = _readCommit();
  final temp = Directory.systemTemp.createTempSync('mutate');
  try {
    final workers = _createWorkers(temp, all, all);
    final (:time, :reach, proof: _) = await _timeAllInputs(
      workers,
      findsReach: true,
      scenarios: null,
      limit: _measureLimit,
    );
    final Reach(:bodies, :printed) = reach!;
    target.writeAsStringSync(
      '${StoredInputs(commit: commit, casesLength: File(all.cases).lengthSync(), resultsLength: File(all.results).lengthSync(), time: time, bodies: bodies, called: printed)}',
    );
  } on _UnchangedFails catch (error) {
    stderr.writeln(error.message);
    exitCode = 2;
  } finally {
    temp.deleteSync(recursive: true);
    await lock.close();
  }
}

StoredInputs _readMeasured(File file, _Stored all) {
  final result = StoredInputs.parse(file.readAsStringSync());
  if (!result.isFor(
    commit: _readCommit(),
    casesLength: File(all.cases).lengthSync(),
    resultsLength: File(all.results).lengthSync(),
  )) {
    stderr.writeln('${file.path} is from another commit or other inputs.');
    exit(2);
  }
  return result;
}

/// Runs all stored inputs of [scenarios] with the unchanged files and returns the
/// time of the slowest worker, and with [findsReach] which scenarios call which
/// function.
///
/// All workers do it at the same time, because the limit for a fault needs the
/// time that a step takes while the others are busy. The one that finds the
/// functions does it with marks, which make it a little slower.
Future<_AllInputs> _timeAllInputs(
  List<_Worker> workers, {
  required bool findsReach,
  required Set<String>? scenarios,
  Duration? limit,
}) async {
  Reach? reach;
  final outcomes = await Future.wait([
    for (final worker in workers)
      if (findsReach && worker == workers.last)
        worker.findReach().then((found) {
          reach = found;
          return null;
        })
      else
        worker.tryAllInputs(scenarios, limit: limit),
  ]);
  _checkUnchanged('The unchanged files fail', workers, outcomes);
  final time = _slowest(workers, _allInputs);
  // Shows in the logs how near the step comes to its limit.
  stdout.writeln('The step "$_allInputs" takes ${time.inSeconds} s.');
  return (time: time, reach: reach, proof: null);
}

Duration _slowest(List<_Worker> workers, String step) =>
    [for (final worker in workers) worker.durations[step]!]
        .reduce((a, b) => a > b ? a : b);

/// Something fails without a fault.
class const _UnchangedFails(final String message) implements Exception;

/// Throws [_UnchangedFails] if one of [outcomes] is a failure.
///
/// Without this, a broken setup would look like perfect tests.
void _checkUnchanged(
  String message,
  List<_Worker> workers,
  List<_Outcome?> outcomes,
) {
  for (final (index, outcome) in outcomes.indexed) {
    if (outcome == null) continue;
    // The step that failed is the last one.
    final MapEntry(key: step, value: time) =
        workers[index].durations.entries.last;
    throw _UnchangedFails(
      '$message (${outcome.name}) in the step "$step" after '
      '${time.inSeconds} s.',
    );
  }
}

/// The limit for a step that takes [time] without a fault.
///
/// A fault that ends in a loop counts as found. A run that is only slow must not.
Duration _limitFor(Duration time) =>
    time * 4 > _minimumLimit ? time * 4 : _minimumLimit;

/// Whether the log says already how fast this machine is.
bool _hasToldSpeed = false;

/// Tries [mutants] and returns those it has a result for, and how many of them
/// nothing noticed or explains.
///
/// [allInputs] is from a run without a fault. It calls [onCaught] for each fault
/// that something caught, and [onHanging] for each with which a scenario hung, at
/// once. Those of [proven] with the same source are tried with a short limit first.
Future<({int open, Iterable<Mutant> tried})> _mutate(
  Unit unit,
  List<Mutant> mutants,
  List<_Worker> workers,
  Set<(String, String)> explained,
  _AllInputs allInputs, {
  required void Function(CaughtFault fault) onCaught,
  required String round,
  required List<HangingFault> proven,
  required void Function(HangingFault fault) onHanging,
}) async {
  final source = File(unit.dart).readAsStringSync();
  final hash = HangingFault.hashOf(source);
  if (mutants.isEmpty) return (open: 0, tried: const <Mutant>[]);
  stdout.writeln('${unit.dart}: begins.');
  final ids = {for (final mutant in mutants) mutant.id};
  final hungIn = {
    for (final fault in proven)
      if (fault.file == unit.dart &&
          fault.source == hash &&
          ids.contains(fault.id))
        fault.id: fault.scenario,
  };
  final provenSteps = <String, Duration>{};
  for (final scenario in hungIn.values.toSet()) {
    final outcomes = await Future.wait([
      for (final worker in workers) worker.tryScenario(scenario, limit: null),
    ]);
    _checkUnchanged(
      '${unit.dart}: the unchanged file fails',
      workers,
      outcomes,
    );
    provenSteps[scenario] = _slowest(workers, _firstInputsOf(scenario));
  }
  // At the same time, as in [_timeAllInputs].
  final unchanged = await Future.wait([
    for (final worker in workers)
      worker.tryFirstSteps(
        unit,
        source,
        limits: const {},
        scenarios: _scenariosOf(unit),
      ),
  ]);
  _checkUnchanged('${unit.dart}: the unchanged file fails', workers, unchanged);
  if (allInputs.proof != null &&
      !_hasToldSpeed &&
      !_needsFlutter(unit) &&
      _scenariosOf(unit) == null) {
    // For `tools/lib/fault_times.dart`, in place of the time for all.
    _hasToldSpeed = true;
    stdout.writeln(
      'The step "$_firstInputs" takes '
      '${_slowest(workers, _firstInputs).inSeconds} s.',
    );
  }

  // Each step has its own limit, from the slowest worker: the last step takes ten
  // times as long as the first, which finds most loops.
  final limits = {
    for (final step in workers.first.durations.keys)
      step: _limitFor(_slowest(workers, step)),
    _allInputs: _limitFor(allInputs.time),
  };

  // Then the tests find many faults that would cost all scenarios before.
  final areTestsQuick =
      unit.testPaths.fold(
        Duration.zero,
        (sum, test) => workers.first.durations.containsKey(test)
            ? sum + _slowest(workers, test)
            : sum,
      ) <
      (workers.first.durations.containsKey(_firstInputs)
          ? _slowest(workers, _firstInputs)
          : Duration.zero);

  final outcomes = <Mutant, _Outcome>{};
  final queue = mutants.reversed.toList();
  final progress = Timer.periodic(const Duration(minutes: 5), (_) {
    stdout.writeln(
      '  ${outcomes.length} of ${mutants.length} tried, the last at line '
      '${outcomes.keys.lastOrNull?.line}',
    );
  });
  await Future.wait([
    for (final worker in workers)
      () async {
        try {
          while (queue.isNotEmpty) {
            final mutant = queue.removeLast();
            final reach = allInputs.reach;
            final called = reach?.scenariosFor(unit.dart, mutant.offset);
            final faulty = mutant.apply(source);
            final tried = await tryFault(
              proven: hungIn[mutant.id],
              hangsAgain: (scenario) async {
                worker.restore(unit, faulty);
                return await worker.tryScenario(
                      scenario,
                      limit: _limitFor(provenSteps[scenario]!),
                    ) ==
                    .timeout;
              },
              ordinary: () async => (
                outcome: await worker.attempt(
                  unit,
                  faulty,
                  limits: limits,
                  scenarios: called ?? _scenariosOf(unit),
                  testsFirst: reach != null && called == null && areTestsQuick,
                  proof: allInputs.proof,
                  unchanged: source,
                ),
                hungIn: worker.hungIn,
              ),
              hanging: _Outcome.timeout,
            );
            final outcome = outcomes[mutant] = tried.outcome;
            if (tried.hungIn case final scenario?) {
              onHanging(
                HangingFault(
                  file: unit.dart,
                  id: mutant.id,
                  source: hash,
                  scenario: scenario,
                  isFromList: tried.isFromList,
                ),
              );
            }
            if (worker.caughtBy case final by?) {
              onCaught(
                CaughtFault(
                  file: unit.dart,
                  id: mutant.id,
                  code: codeOf(mutant, source),
                  by: by,
                  round: round,
                ),
              );
            }
            // At once, so that a run that is stopped says how far it came.
            final hasRow = explained.contains((unit.dart, mutant.id));
            final note = switch (outcome) {
              .survived when !hasRow => 'survived',
              .survived => null,
              _ when hasRow =>
                'did not survive (${outcome.name}) in spite of its row in '
                    'equivalent_mutants.tsv',
              .timeout => 'timed out',
              // Few inputs notice it: neither the first ones nor a test did.
              .parity when worker.durations.keys.last == _allInputs =>
                'found only by "$_allInputs", in ${worker._lastScenario}',
              _ => null,
            };
            if (note != null) {
              stdout.writeln(
                '  $note: ${unit.dart}:${mutant.line} ${mutant.id}',
              );
            }
          }
          worker.restore(unit, source);
        } on _UnchangedFails {
          // The others need not try what nobody can trust.
          queue.clear();
          rethrow;
        }
      }(),
  ]).whenComplete(progress.cancel);

  int count(_Outcome outcome) =>
      outcomes.values.where((value) => value == outcome).length;
  final survivors = [
    for (final mutant in mutants)
      if (outcomes[mutant] == _Outcome.survived) mutant,
  ];
  final open = withoutExplained(unit.dart, survivors, explained);
  stdout.writeln(
    '${unit.dart}: ${mutants.length} faults, ${count(_Outcome.parity)} found '
    'by parity, ${count(_Outcome.tests)} by tests, '
    '${count(_Outcome.timeout)} timed out, ${count(_Outcome.invalid)} did not '
    'compile, ${survivors.length} survived (${open.length} unexplained).',
  );
  if (_needsFlutter(unit) || (_scenariosOf(unit)?.isEmpty ?? false)) {
    stdout.writeln('  Tried by its tests alone, not compared with upstream.');
  }
  if (open.isNotEmpty) {
    final beside = testsBeside(unit.dart, {
      for (final file in dartFiles('packages'))
        if (file.path.endsWith('_test.dart'))
          file.path: file.readAsStringSync(),
    }, known: unit.testPaths);
    if (beside.isNotEmpty) {
      stdout.writeln(
        '  Not tried, as the row of the file does not name them, although they '
        'import it:\n    ${beside.join('\n    ')}',
      );
    }
  }
  return (open: open.length, tried: outcomes.keys);
}

/// The names of the steps that are no test file.
const _firstInputs = 'first inputs of each scenario';
const _allInputs = 'all stored inputs';

String _firstInputsOf(String scenario) => 'first inputs of $scenario';

const _flutterTests = 'tests with Flutter';

/// The memory that one process of `flutter test` may take, in kilobytes, for the
/// same reason as [_heapLimit].
const _flutterMemoryLimit = 2 * 1024 * 1024;

/// What tests read from `upstream/`. Without it the tests that need it fail, also
/// before the first fault, which stops the run.
const _fixtures = [
  'upstream/src/vs/editor/test/node/diffing/fixtures',
  'upstream_packages/oniguruma/test',
  'upstream_packages/vscode-textmate/test-cases',
];

/// A copy of the packages in which one fault at a time is tried.
class _Worker {
  _Worker(this.root, this.quick, this.all) {
    for (final directory in [
      'packages/donaco',
      'packages/fonaco',
      'packages/dextmate',
      'packages/avide_textmate',
      'parity/lib',
      'parity/bin',
      for (final fixtures in _fixtures)
        if (Directory(fixtures).existsSync()) fixtures,
    ]) {
      for (final entity in Directory(directory).listSync(recursive: true)) {
        if (entity is File) {
          final target = File('$root/${entity.path}');
          target.parent.createSync(recursive: true);
          entity.copySync(target.path);
        }
      }
    }
    Directory('$root/.dart_tool').createSync();
    // `flutter test` reads the second one.
    for (final name in ['package_config.json', 'package_graph.json']) {
      File('.dart_tool/$name').copySync('$root/.dart_tool/$name');
    }
  }

  final String root;
  final _Stored quick;
  final _Stored all;

  /// The time that each step of the last [attempt] took.
  final Map<String, Duration> durations = {};

  late Map<String, Duration> _limits;

  /// The scenario that found the last fault, which often finds the next one.
  String? _lastScenario;

  /// Which of the [Catchers] caught the fault of the last [attempt]. Null if none
  /// did.
  String? caughtBy;

  /// The scenario that the last [attempt] did not finish within the limit for the
  /// first inputs, or null.
  String? hungIn;

  void restore(Unit unit, String source) =>
      File('$root/${unit.dart}').writeAsStringSync(source);

  Future<_Outcome> attempt(
    Unit unit,
    String source, {
    required Map<String, Duration> limits,
    required Set<String>? scenarios,
    required bool testsFirst,
    required StoredInputsProof? proof,
    required String unchanged,
  }) async {
    caughtBy = hungIn = null;
    if (await tryFirstSteps(
          unit,
          source,
          limits: limits,
          scenarios: scenarios,
          testsFirst: testsFirst,
        )
        case final outcome?) {
      return outcome;
    }
    if (_needsFlutter(unit)) return .survived;
    while (true) {
      final limit = proof?.limit ?? limits[_allInputs]!;
      _limits = {_allInputs: limit};
      final outcome = await _replay(_allInputs, all, scenarios: scenarios);
      if (outcome == null) return .survived;
      if (proof == null) return outcome;
      final counts = await proof.check(switch (outcome) {
        .timeout => TooSlow(limit),
        .parity when caughtBy != Catchers.anyScenario => Differs(
          _lastScenario!,
        ),
        _ => const Crashes(),
      }, runUnchanged: (scenario) => _timeUnchanged(unit, unchanged, scenario));
      if (counts) return outcome;
      caughtBy = null;
      restore(unit, source);
    }
  }

  /// How long all stored inputs of [scenario], or of all those of [unit] with null,
  /// take with the unchanged [source].
  ///
  /// The others may wait for the same proof. A limit needs the time that a step
  /// takes while they are busy, so that all inputs run as often side by side as
  /// there are workers.
  Future<Duration> _timeUnchanged(
    Unit unit,
    String source,
    String? scenario,
  ) async {
    restore(unit, source);
    // The time of the fault stays, as it says by which step it was noticed.
    final before = durations[_allInputs]!;
    // There are more runs at a time than usual.
    _limits = const {_allInputs: _measureLimit};
    final outcomes = await Future.wait([
      for (var i = 0; i < (scenario == null ? _workerCount : 1); i++)
        _replay(
          _allInputs,
          all,
          scenarios: scenario == null ? _scenariosOf(unit) : {scenario},
        ),
    ]);
    final outcome = outcomes.nonNulls.firstOrNull;
    // Of the slowest, which wrote it last.
    final time = durations[_allInputs]!;
    durations[_allInputs] = before;
    if (outcome != null) {
      throw _UnchangedFails(
        '${unit.dart}: the unchanged file fails (${outcome.name}) in the step '
        '"$_allInputs" after ${time.inSeconds} s.',
      );
    }
    return time;
  }

  /// Finds which scenarios call which function, with all stored inputs.
  Future<Reach> findReach() async {
    durations.clear();
    final marker = FunctionMarker();
    final sources = <File, String>{};
    for (final entity in [
      for (final package in ['donaco', 'dextmate'])
        ...Directory('$root/packages/$package/lib').listSync(recursive: true),
    ]) {
      if (entity is File && entity.path.endsWith('.dart')) {
        final source = sources[entity] = entity.readAsStringSync();
        final path = entity.path.substring(root.length + 1);
        entity.writeAsStringSync(marker.mark(path, source));
      }
    }
    final watch = Stopwatch()..start();
    final result = await Process.run('dart', [
      '--enable-asserts',
      '--packages=.dart_tool/package_config.json',
      'parity/bin/called.dart',
      all.cases,
      all.results,
      '${marker.bodies.length}',
    ], workingDirectory: root);
    durations[_allInputs] = watch.elapsed;
    sources.forEach((file, source) => file.writeAsStringSync(source));
    if (result.exitCode != 0) {
      stderr.writeln('The marked files fail:\n${result.stderr}');
      exit(2);
    }
    return Reach(marker.bodies, result.stdout as String);
  }

  /// Tries all stored inputs with the files as they are.
  Future<_Outcome?> tryAllInputs(Set<String>? scenarios, {Duration? limit}) {
    _limits = {_allInputs: ?limit};
    durations.clear();
    return _replay(_allInputs, all, scenarios: scenarios);
  }

  /// Tries the first inputs of [scenario] with the files as they are now.
  Future<_Outcome?> tryScenario(String scenario, {required Duration? limit}) {
    final step = _firstInputsOf(scenario);
    _limits = {step: ?limit};
    return _replay(step, quick, scenarios: {scenario});
  }

  /// Tries the steps before all stored inputs, those of the core with
  /// [testsFirst] in the other order.
  Future<_Outcome?> tryFirstSteps(
    Unit unit,
    String source, {
    required Map<String, Duration> limits,
    Set<String>? scenarios,
    bool testsFirst = false,
  }) async {
    _limits = limits;
    durations.clear();
    restore(unit, source);
    final (view, core) = (<String>[], <String>[]);
    for (final test in unit.testPaths) {
      (test.startsWith(_flutterPackage) ? view : core).add(test);
    }
    // The core imports nothing of the view, so that neither a scenario nor a test
    // of the core notices a fault there.
    if (!_needsFlutter(unit)) {
      Future<_Outcome?> replay() => _replay(
        _firstInputs,
        quick,
        first: _lastScenario ?? '',
        scenarios: scenarios,
      );
      final steps = [
        if (!testsFirst) replay,
        for (final test in core) () => _run(test, [test], _Outcome.tests),
        if (testsFirst) replay,
      ];
      for (final step in steps) {
        final outcome = await step();
        if (outcome != null) return outcome;
      }
    }
    // Without the name of a file `flutter test` would run all of them.
    return view.isEmpty ? null : await _runFlutter(view);
  }

  /// Tries [stored] inputs, with those of the scenario [first] at the start if
  /// it is not null, and only those of [scenarios] if they are not null.
  Future<_Outcome?> _replay(
    String step,
    _Stored stored, {
    String? first,
    Set<String>? scenarios,
  }) async {
    if (scenarios != null && scenarios.isEmpty) return null;
    return await _run(step, [
      'parity/bin/replay.dart',
      stored.cases,
      stored.results,
      if (first != null) '--first=$first',
      if (scenarios != null) '--only=${scenarios.join(',')}',
    ], _Outcome.parity);
  }

  /// Runs all of [tests], which are of `fonaco`, together: to start `flutter test`
  /// takes longer than most of them.
  Future<_Outcome?> _runFlutter(List<String> tests) async {
    final watch = Stopwatch()..start();
    // It leaves about 90 MB there when it is killed.
    final temporary = Directory('$root/tmp')..createSync();
    final process = await Process.start(
      'flutter',
      [
        'test',
        '--no-pub',
        '--reporter=json',
        for (final test in tests) test.substring(_flutterPackage.length),
      ],
      workingDirectory: '$root/$_flutterPackage',
      environment: {'TMPDIR': temporary.absolute.path},
    );
    final output = process.stdout.transform(utf8.decoder).join();
    final errors = process.stderr.transform(utf8.decoder).join();
    var timedOut = false;
    var isEnded = false;
    Future<void> kill() async {
      timedOut = true;
      (await ProcessTree.read(process.pid)).kill();
    }

    // The engine of Flutter takes no limit for its memory as the VM does.
    unawaited(() async {
      while (!isEnded) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (isEnded) return;
        final tree = await ProcessTree.read(process.pid);
        if (tree.largest > _flutterMemoryLimit) return await kill();
      }
    }());
    final code = await process.exitCode.timeout(
      _limits[_flutterTests] ?? _baselineLimit,
      onTimeout: () async {
        await kill();
        return await process.exitCode;
      },
    );
    isEnded = true;
    final printed = '${await output}${await errors}';
    durations[_flutterTests] = watch.elapsed;
    temporary.deleteSync(recursive: true);
    // The last line can be cut off when it was killed.
    final (:failed, :unfinished) = readFailedFiles([
      for (final line in const LineSplitter().convert(printed))
        if (line.endsWith('}')) line,
    ]);
    String firstOf(Set<String> files) =>
        tests.firstWhere((test) => files.any((file) => file.endsWith(test)));
    if (timedOut) {
      // None had begun when Flutter itself took so long.
      caughtBy = Catchers.test(
        unfinished.isEmpty ? tests.first : firstOf(unfinished),
      );
      return _Outcome.timeout;
    }
    if (code == 0) return null;
    if (printed.contains('Compilation failed')) {
      caughtBy = Catchers.compiler;
      return _Outcome.invalid;
    }
    // A run that ended without a test that failed says nothing about the fault.
    if (failed.isEmpty) {
      stderr.writeln(printed);
      throw StateError('`flutter test` ended with $code and no failed test');
    }
    caughtBy = Catchers.test(firstOf(failed));
    return _Outcome.tests;
  }

  Future<_Outcome?> _run(
    String step,
    List<String> arguments,
    _Outcome onFailure,
  ) async {
    final watch = Stopwatch()..start();
    final process = await Process.start('dart', [
      // As `dart test` does. Without it no test could notice a fault in an
      // assert, nor one that only an assert finds.
      '--enable-asserts',
      '--old_gen_heap_size=$_heapLimit',
      '--packages=.dart_tool/package_config.json',
      ...arguments,
    ], workingDirectory: root);
    final output = process.stdout.transform(utf8.decoder).join();
    String? scenario;
    final errors = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .forEach((line) {
          if (line.startsWith(kScenarioBegins)) {
            scenario = line.substring(kScenarioBegins.length);
          }
        });
    var timedOut = false;
    final code = await process.exitCode.timeout(
      _limits[step] ?? _baselineLimit,
      onTimeout: () {
        timedOut = true;
        process.kill(ProcessSignal.sigkill);
        return process.exitCode;
      },
    );
    final printed = await output;
    await errors;
    durations[step] = watch.elapsed;
    final isTest = onFailure == .tests;
    if (timedOut) {
      caughtBy = isTest ? Catchers.test(step) : Catchers.anyScenario;
      if (step == _firstInputs) hungIn = scenario;
      return _Outcome.timeout;
    }
    // The VM's exit code for a compile error.
    if (code == 254) {
      caughtBy = Catchers.compiler;
      return _Outcome.invalid;
    }
    if (code == 0) return null;
    if (isTest) {
      caughtBy = Catchers.test(step);
    } else if (printed.isEmpty) {
      caughtBy = Catchers.anyScenario;
    } else {
      _lastScenario = printed;
      caughtBy = Catchers.scenario(printed);
    }
    return onFailure;
  }
}

/// The difference between the working directory and a commit.
class _Change(final String reference) {
  static const _explained = 'port/ledger/equivalent_mutants.tsv';

  late final Set<String> _paths = _git(['--name-only']).split('\n').toSet();

  /// The faults that had a row in `equivalent_mutants.tsv` and have none now.
  late final Set<(String, String)> _withoutRow = {
    for (final line in _diff(_explained).split('\n'))
      if (line.startsWith('-') && !line.startsWith('---'))
        if (line.substring(1).split('\t') case [final file, final id, _])
          (file, id),
  };

  bool concerns(Unit unit) =>
      _paths.contains(unit.dart) ||
      unit.testPaths.any(_paths.contains) ||
      _withoutRow.any((row) => row.$1 == unit.dart);

  /// The faults of [all], which are those of [unit], that this may change.
  List<Mutant> faultsOf(Unit unit, List<Mutant> all) {
    if (unit.testPaths.any(
      (path) => _paths.contains(path) && removesFromTests(_diff(path)),
    )) {
      return all;
    }
    final inMembers = inChangedMembers(
      all,
      _paths.contains(unit.dart)
          ? parseChangedLines(_diff(unit.dart))
          : const {},
    ).toSet();
    return [
      for (final mutant in all)
        if (inMembers.contains(mutant) ||
            _withoutRow.contains((unit.dart, mutant.id)))
          mutant,
    ];
  }

  final Map<String, String> _diffs = {};

  String _diff(String path) =>
      _diffs[path] ??= _git(['--unified=0', '--', path]);

  String _git(List<String> arguments) {
    final diff = Process.runSync('git', ['diff', reference, ...arguments]);
    if (diff.exitCode != 0) {
      stderr.write(diff.stderr);
      exit(2);
    }
    return diff.stdout as String;
  }
}
