/// Checks that no ported test file lacks a test of its upstream file.
///
/// Usage: dart run tools/check_tests.dart
///
/// `tools/check_port.dart` reads the names in the sources, so that it does not
/// see a test whose name is computed or that a helper declares. This one lets
/// both sides register their tests: the upstream files in Node, where nothing of
/// them runs, and the Dart files by running them. It compares the names and how
/// often each occurs, not what the tests do.
///
/// Needs `upstream/` and `npm ci --prefix parity`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:code_studio_tools/ledger.dart';
import 'package:code_studio_tools/repository.dart';
import 'package:code_studio_tools/test_report.dart';

Future<void> main() async {
  // One upstream file can have its tests in several Dart files.
  final ports = <String, List<String>>{};
  final packages = <String, List<String>>{};
  for (final file in dartFiles('packages')) {
    if (!file.path.endsWith('_test.dart')) continue;
    final upstream = upstreamTestOf(file.readAsStringSync());
    if (upstream == null) continue;
    ports.putIfAbsent(upstream, () => []).add(file.path);
    final [_, package, ...path] = file.path.split('/');
    packages.putIfAbsent('packages/$package', () => []).add(path.join('/'));
  }

  final (upstream, reports) = await (
    _run('node', ['parity/upstream_tests.mjs', ...ports.keys]),
    Future.wait([
      for (final MapEntry(key: package, value: files) in packages.entries)
        _run('dart', [
          'test',
          '--reporter=json',
          ...files,
        ], directory: package).then(
          (output) =>
              readPassedTests(const LineSplitter().convert(output))
                  .map((file, names) => MapEntry('$package/$file', names)),
        ),
    ]),
  ).wait;
  final registered = jsonDecode(upstream) as Map<String, Object?>;
  final passed = {for (final report in reports) ...report};

  final problems = <String>[];
  // `tools/check_port.dart` reports what is wrong with the rows.
  final excused = readExcusedTests([], const {});
  var total = 0;
  for (final MapEntry(key: path, value: dartFiles) in ports.entries) {
    final names = (registered[path]! as List<Object?>).cast<String>();
    if (names.isEmpty) problems.add('$path: registers no test');
    total += names.length;
    final missing = missingTests(names, [
      for (final file in dartFiles) ...?passed[file],
    ], excused[path] ?? const []);
    for (final name in missing) {
      problems.add('${dartFiles.join(', ')}: missing upstream test "$name"');
    }
  }
  if (problems.isNotEmpty) {
    problems.forEach(stderr.writeln);
    stderr.writeln('${problems.length} problems.');
    exit(1);
  }
  stdout.writeln(
    'All $total tests of ${ports.length} upstream files are ported or excused.',
  );
}

Future<String> _run(
  String executable,
  List<String> arguments, {
  String? directory,
}) async {
  final result = await Process.run(
    executable,
    arguments,
    workingDirectory: directory,
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  if (result.exitCode != 0) {
    stderr.writeln(
      '$executable failed in ${directory ?? '.'}:\n'
      '${result.stdout}${result.stderr}',
    );
    exit(2);
  }
  return result.stdout as String;
}
