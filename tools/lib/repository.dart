/// Reads the state of the port from the files of this repository.
library;

import 'dart:convert';
import 'dart:io';

import 'interfaces.dart';
import 'ledger.dart';
import 'status.dart';
import 'test_names.dart';
import 'windows.dart';

/// How the Dart tests cover the upstream tests.
class PortedTests {
  PortedTests({
    required this.upstream,
    required this.declared,
    required this.complete,
    required this.split,
    required this.ofVsCode,
    required this.ofPackages,
    required this.problems,
  });

  /// The upstream test files in the ledger.
  final Set<String> upstream;

  /// Those of them that a Dart test file names.
  final Set<String> declared;

  /// Dart test files that miss nothing of the upstream file they name.
  final Set<String> complete;

  /// The Dart files of each upstream test file that is ported in several.
  final Map<String, List<String>> split;

  /// The upstream tests in scope that have a literal name, without those that can
  /// never apply.
  final TestCount ofVsCode;

  /// The same for the packages that VS Code uses.
  final TestCount ofPackages;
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
  final (:complete, :split, :matched) = matchPortedTests(
    {
      for (final file in dartFiles('packages'))
        if (file.path.endsWith('_test.dart'))
          file.path: file.readAsStringSync(),
    },
    {
      for (final MapEntry(:key, :value) in upstreamTests.entries)
        key: ((value! as Map<String, Object?>)['active']! as List<Object?>)
            .cast<String>(),
    },
    excused,
    problems,
  );
  // One that waits for a port is work that is left.
  final never = excusedNames(rows.where((row) => row.waitsFor == null));
  final total = <String, int>{};
  for (final MapEntry(key: path, value: entry) in upstreamTests.entries) {
    if (defaultUnit(path).status == UnitStatus.skip) continue;
    final names = ((entry! as Map<String, Object?>)['active']! as List<Object?>)
        .cast<String>();
    total[path] = missingTests(names, const [], never[path] ?? const []).length;
  }
  int sum(Map<String, int> counts, {required bool ofVsCode}) => [
    for (final MapEntry(:key, :value) in counts.entries)
      if (isOfVsCode(key) == ofVsCode) value,
  ].fold(0, (a, b) => a + b);
  TestCount count({required bool ofVsCode}) => (
    matched: sum(matched, ofVsCode: ofVsCode),
    total: sum(total, ofVsCode: ofVsCode),
  );
  return PortedTests(
    upstream: upstreamTests.keys.toSet(),
    declared: matched.keys.toSet(),
    complete: complete,
    split: split,
    ofVsCode: count(ofVsCode: true),
    ofPackages: count(ofVsCode: false),
    problems: problems,
  );
}

/// Finds the names of [upstream], by file, in the Dart test files [sources], by
/// path, and adds each that is missing to [problems]. `matched` says how many each
/// upstream file has.
///
/// One upstream file can have its tests in several Dart files, such as those of
/// the widget in both packages. Together they need each name as often as upstream
/// has it.
({
  Set<String> complete,
  Map<String, List<String>> split,
  Map<String, int> matched,
})
matchPortedTests(
  Map<String, String> sources,
  Map<String, List<String>> upstream,
  Map<String, List<String>> excused,
  List<String> problems,
) {
  final complete = <String>{};
  final ports = <String, ({List<String> paths, List<String> names})>{};
  for (final MapEntry(key: path, value: source) in sources.entries) {
    final test = upstreamTestOf(source);
    if (test == null) {
      complete.add(path);
    } else if (!upstream.containsKey(test)) {
      problems.add('$path: unknown upstream test $test');
    } else {
      ports.putIfAbsent(test, () => (paths: [], names: []))
        ..paths.add(path)
        ..names.addAll(readTestNames(source).active);
    }
  }
  final matched = <String, int>{};
  for (final MapEntry(key: test, value: (:paths, names: ported))
      in ports.entries) {
    final names = upstream[test]!;
    final missing = missingTests(names, ported, excused[test] ?? const []);
    // An excused test is not a ported one.
    matched[test] = names.length - missingTests(names, ported, const []).length;
    if (missing.isEmpty) complete.addAll(paths);
    for (final name in missing) {
      problems.add('${paths.join(', ')}: missing upstream test "$name"');
    }
  }
  final split = {
    for (final MapEntry(:key, value: (:paths, names: _)) in ports.entries)
      if (paths.length > 1) key: paths,
  };
  return (complete: complete, split: split, matched: matched);
}

/// Checks that for each upstream test file in [split] one of [units] names all
/// of its Dart files.
///
/// Without that a verified row could name only one of them, and nothing would say
/// that some of the tests are in another file.
List<String> checkSplitTests(
  List<Unit> units,
  Map<String, List<String>> split,
) => [
  for (final MapEntry(key: test, value: paths) in split.entries)
    if (!units.any((unit) => unit.testPaths.toSet().containsAll(paths)))
      '$test: no unit names all of its files: ${paths.join(', ')}',
];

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
    tests: tests.ofVsCode,
    testsApart: tests.ofPackages,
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
        .map((file) => File(withSlashes(file.path)))
        .where((file) => file.path.endsWith('.dart'))
        .where((file) => !file.path.contains('/.dart_tool/'))
        .where((file) => !file.path.contains('/build/'));
