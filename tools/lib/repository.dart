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

  /// Upstream tests in scope that have a literal name, without those that can
  /// never apply.
  final int total;
  final List<String> problems;
}

PortedTests readPortedTests() {
  final problems = <String>[];
  final upstreamTests = jsonDecode(
    File('port/ledger/upstream_tests.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final rows = readExcusedTests(problems);
  for (final row in rows) {
    if (!upstreamTests.containsKey(row.file)) {
      problems.add('excused_tests.tsv: unknown upstream test ${row.file}');
    }
  }
  final excused = excusedNames(rows);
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
  // One that waits for a port is work that is left.
  final never = excusedNames(rows.where((row) => row.waitsFor == null));
  var total = 0;
  for (final MapEntry(key: path, value: entry) in upstreamTests.entries) {
    if (defaultUnit(path).status == UnitStatus.skip) continue;
    final names = ((entry! as Map<String, Object?>)['active']! as List<Object?>)
        .cast<String>();
    total += missingTests(names, const [], never[path] ?? const []).length;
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

/// The rows of `excused_tests.tsv`. What is wrong with them goes to [problems].
List<ExcusedTest> readExcusedTests(List<String> problems) => parseExcusedTests(
  File('port/ledger/excused_tests.tsv').readAsStringSync(),
  parseUnits(File('port/ledger/units.tsv').readAsStringSync()),
  problems,
);

/// The names of [tests] by upstream test file.
Map<String, List<String>> excusedNames(Iterable<ExcusedTest> tests) {
  final result = <String, List<String>>{};
  for (final test in tests) {
    result.putIfAbsent(test.file, () => []).add(test.name);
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
