/// Checks that `donaco` is platform-free and that the ledger tells the truth.
///
/// Usage: dart run tools/check_port.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:code_studio_tools/ledger.dart';
import 'package:code_studio_tools/purity.dart';
import 'package:code_studio_tools/test_names.dart';

void main() {
  final problems = <String>[];

  for (final file in _dartFiles('packages/donaco/lib')) {
    for (final uri in findForbiddenImports(file.readAsStringSync())) {
      problems.add('${file.path}: donaco may not use $uri');
    }
  }

  final upstreamTests = jsonDecode(
    File('port/ledger/upstream_tests.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final excused = _readExcused(problems, upstreamTests);

  // Every Dart test that claims an upstream file must cover all of it.
  final complete = <String>{};
  var matched = 0;
  for (final file in _dartFiles('packages')) {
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
    final missing = missingTests(
      names,
      readTestNames(source).active,
      excused[upstream] ?? const [],
    );
    matched += names.length - missing.length;
    if (missing.isEmpty) complete.add(file.path);
    for (final name in missing) {
      problems.add('${file.path}: missing upstream test "$name"');
    }
  }

  final units = parseUnits(File('port/ledger/units.tsv').readAsStringSync());
  final counts = {for (final status in UnitStatus.values) status: 0};
  for (final unit in units) {
    counts[unit.status] = counts[unit.status]! + 1;
    void report(String problem) => problems.add('${unit.upstream}: $problem');
    switch (unit.status) {
      case UnitStatus.todo:
        break;
      case UnitStatus.skip:
        if (unit.note.isEmpty) report('a skipped unit needs a reason');
      case UnitStatus.partial:
        if (!File(unit.dart).existsSync()) report('no file "${unit.dart}"');
        if (unit.note.isEmpty) report('a partial unit must name what is open');
      case UnitStatus.verified:
        if (!File(unit.dart).existsSync()) report('no file "${unit.dart}"');
        if (unit.testPaths.isEmpty) report('a verified unit needs a test');
        for (final path in unit.testPaths) {
          if (!complete.contains(path)) report('$path is not complete');
        }
    }
  }

  final total = upstreamTests.values
      .map((e) => ((e! as Map<String, Object?>)['active']! as List).length)
      .fold(0, (a, b) => a + b);
  stdout.writeln(
    'Units: ${counts.entries.map((e) => '${e.value} ${e.key.name}').join(', ')}.'
    '\nUpstream tests matched by name: $matched of $total.',
  );
  problems.forEach(stderr.writeln);
  if (problems.isNotEmpty) exit(1);
}

Map<String, List<String>> _readExcused(
  List<String> problems,
  Map<String, Object?> upstreamTests,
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
    if (!upstreamTests.containsKey(cells[0])) {
      problems.add('excused_tests.tsv: unknown upstream test ${cells[0]}');
    }
    result.putIfAbsent(cells[0], () => []).add(cells[1]);
  }
  return result;
}

Iterable<File> _dartFiles(String root) =>
    Directory(root)
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .where((file) => !file.path.contains('/.dart_tool/'))
        .where((file) => !file.path.contains('/build/'));
