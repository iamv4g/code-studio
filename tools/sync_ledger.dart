/// Rebuilds the ledger's file and test lists from `upstream/`.
///
/// Rows that exist keep their status; new upstream files are added as `todo`.
///
/// Usage: dart run tools/sync_ledger.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:code_studio_tools/imports.dart';
import 'package:code_studio_tools/ledger.dart';
import 'package:code_studio_tools/test_names.dart';

void main() {
  final root = Directory('upstream/src/vs/editor');
  if (!root.existsSync()) {
    stderr.writeln('Run `dart run tools/fetch_upstream.dart` first.');
    exit(1);
  }
  final unitsFile = File('port/ledger/units.tsv');
  final units = {
    if (unitsFile.existsSync())
      for (final unit in parseUnits(unitsFile.readAsStringSync()))
        unit.upstream: unit,
  };
  final tests = <String, Object>{};
  final dependencies = <String, Object>{};
  final files = root.listSync(recursive: true).whereType<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final path = file.path.substring('upstream/'.length);
    if (path.endsWith('.test.ts')) {
      final names = readTestNames(file.readAsStringSync());
      tests[path] = {
        'active': names.active,
        'skipped': names.skipped,
        'dynamic': names.dynamicCount,
      };
    } else if (isTrackedSource(path)) {
      units.putIfAbsent(path, () => defaultUnit(path));
    }
  }
  for (final MapEntry(key: path, value: unit) in units.entries.toList()) {
    final file = File('upstream/$path');
    if (!file.existsSync()) {
      stderr.writeln('$path is in the ledger but not upstream.');
      exitCode = 1;
      continue;
    }
    final source = file.readAsStringSync();
    units[path] = unit.withLines('\n'.allMatches(source).length);
    dependencies[path] = readImports(path, source);
  }
  unitsFile.writeAsStringSync(formatUnits(units.values));
  File(
    'port/ledger/upstream_tests.json',
  ).writeAsStringSync('${const JsonEncoder.withIndent(' ').convert(tests)}\n');
  File('port/ledger/dependencies.json').writeAsStringSync(
    '${const JsonEncoder.withIndent(' ').convert(dependencies)}\n',
  );
  stdout.writeln('${units.length} units, ${tests.length} upstream test files.');
}
