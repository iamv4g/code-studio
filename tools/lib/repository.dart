/// Reads the state of the port from the files of this repository.
library;

import 'dart:convert';
import 'dart:io';

import 'interfaces.dart';
import 'ledger.dart';
import 'status.dart';
import 'test_names.dart';

/// How the Dart tests cover the upstream tests.
class PortedTests {
  PortedTests({
    required this.complete,
    required this.matched,
    required this.total,
    required this.problems,
  });

  /// Dart test files that miss nothing of the upstream file they name.
  final Set<String> complete;
  final int matched;

  /// Upstream tests in scope that have a literal name and are not excused.
  final int total;
  final List<String> problems;
}

PortedTests readPortedTests() {
  final problems = <String>[];
  final upstreamTests = jsonDecode(
    File('port/ledger/upstream_tests.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final excused = readExcusedTests(problems, upstreamTests.keys.toSet());
  final complete = <String>{};
  var matched = 0;
  for (final file in dartFiles('packages')) {
    if (!file.path.endsWith('_test.dart')) continue;
    final source = file.readAsStringSync();
    final upstream = upstreamTestOf(source);
    if (upstream == null) {
      complete.add(file.path);
      continue;
    }
    final entry = upstreamTests[upstream] as Map<String, Object?>?;
    if (entry == null) {
      problems.add('${file.path}: unknown upstream test $upstream');
      continue;
    }
    final names = (entry['active']! as List<Object?>).cast<String>();
    final ported = readTestNames(source).active;
    final missing = missingTests(names, ported, excused[upstream] ?? const []);
    // An excused test is not a ported one.
    matched += names.length - missingTests(names, ported, const []).length;
    if (missing.isEmpty) complete.add(file.path);
    for (final name in missing) {
      problems.add('${file.path}: missing upstream test "$name"');
    }
  }
  var total = 0;
  for (final MapEntry(key: path, value: entry) in upstreamTests.entries) {
    if (defaultUnit(path).status == UnitStatus.skip) continue;
    final names = ((entry! as Map<String, Object?>)['active']! as List<Object?>)
        .cast<String>();
    total += missingTests(names, const [], excused[path] ?? const []).length;
  }
  return PortedTests(
    complete: complete,
    matched: matched,
    total: total,
    problems: problems,
  );
}

/// Builds the content of `port/STATUS.md`.
String buildStatus(List<Unit> units, PortedTests tests) {
  final stages = [
    for (final stage in jsonDecode(
      File('port/stages.json').readAsStringSync(),
    ) as List<Object?>)
      Stage.fromJson(stage! as Map<String, Object?>),
  ];
  final dependencies = {
    for (final MapEntry(:key, :value) in (jsonDecode(
      File('port/ledger/dependencies.json').readAsStringSync(),
    ) as Map<String, Object?>).entries)
      key: (value! as List<Object?>).cast<String>(),
  };
  return formatStatus(
    units: units,
    stages: stages,
    dependencies: dependencies,
    testsMatched: tests.matched,
    testsTotal: tests.total,
    openInterfaces: [
      for (final row in readInterfaceRows())
        if (row.decision == InterfaceDecision.open) row,
    ],
  );
}

List<InterfaceRow> readInterfaceRows() =>
    parseInterfaceRows(File('port/ledger/interfaces.tsv').readAsStringSync());

InterfaceUses readInterfaceUses() => parseInterfaceUses(
  jsonDecode(File('port/ledger/interfaces.json').readAsStringSync())
      as Map<String, Object?>,
);

Namesakes readNamesakes() => parseNamesakes(
  jsonDecode(File('port/ledger/namesakes.json').readAsStringSync())
      as Map<String, Object?>,
);

/// The types that the packages declare, by file.
Map<String, Map<String, DartKind>> readPackageDeclarations() => {
  for (final file in dartFiles('packages'))
    if (file.path.contains('/lib/'))
      file.path: readDeclarations(file.readAsStringSync()),
};

/// The names in `excused_tests.tsv` by upstream test file. What is wrong with
/// the rows goes to [problems], also a file that is not one of [upstreamTests].
Map<String, List<String>> readExcusedTests(
  List<String> problems,
  Set<String> upstreamTests,
) {
  final result = <String, List<String>>{};
  final lines = File('port/ledger/excused_tests.tsv').readAsLinesSync();
  for (final line in lines.skip(1)) {
    if (line.isEmpty) continue;
    final cells = line.split('\t');
    if (cells.length != 3 || cells.any((cell) => cell.trim().isEmpty)) {
      problems.add('excused_tests.tsv: expected file, name and reason: $line');
      continue;
    }
    if (!upstreamTests.contains(cells[0])) {
      problems.add('excused_tests.tsv: unknown upstream test ${cells[0]}');
    }
    result.putIfAbsent(cells[0], () => []).add(cells[1]);
  }
  return result;
}

Iterable<File> dartFiles(String root) =>
    Directory(root)
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .where((file) => !file.path.contains('/.dart_tool/'))
        .where((file) => !file.path.contains('/build/'));
