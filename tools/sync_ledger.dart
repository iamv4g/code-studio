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
import 'package:code_studio_tools/repository.dart';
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
  final files = [
    for (final directory in [root, ..._packageSources()])
      ...directory.listSync(recursive: true).whereType<File>(),
  ]..sort((a, b) => a.path.compareTo(b.path));
  void addTests(String path, File file) {
    final names = readTestNames(file.readAsStringSync());
    tests[path] = {
      'active': names.active,
      'skipped': names.skipped,
      'dynamic': names.dynamicCount,
    };
  }

  // Of `src/vs/base` and `src/vs/platform` only the tests of files in the
  // ledger count. Upstream keeps some of them elsewhere; those count when a
  // ported test names them.
  for (final path in {
    for (final unit in units.keys) ?siblingTestOf(unit),
    for (final test in dartFiles('packages'))
      ?upstreamTestOf(test.readAsStringSync()),
  }) {
    if (path.startsWith('src/vs/editor/') || !isOfVsCode(path)) continue;
    final file = File(upstreamFileOf(path));
    // The listing has the real spelling, also where the file system ignores
    // case.
    if (file.parent.existsSync() &&
        file.parent.listSync().any((entry) => entry.path == file.path)) {
      addTests(path, file);
    }
  }
  for (final file in files) {
    final path = isOfVsCode(file.path)
        ? file.path.substring('upstream/'.length)
        : file.path;
    if (path.endsWith('.test.ts')) {
      addTests(path, file);
    } else if (isTrackedSource(path)) {
      units.putIfAbsent(path, () => defaultUnit(path));
    }
  }
  for (final MapEntry(key: path, value: unit) in units.entries.toList()) {
    final file = File(upstreamFileOf(path));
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

/// The folders with the sources of the packages that VS Code uses. That of
/// Oniguruma is in C and has nothing for the ledger.
Iterable<Directory> _packageSources() => [
  for (final package in Directory(kUpstreamPackages).listSync())
    if (Directory('${package.path}/src') case final sources
        when sources.existsSync())
      sources,
];
