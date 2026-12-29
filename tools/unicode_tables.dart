/// Writes the tables of Unicode that `dextmate` needs, from those of Oniguruma.
///
/// The matcher has the version of Unicode that VS Code has, on each platform and
/// whatever the SDK knows, so that the same text gets the same tokens.
///
/// Usage: dart run tools/unicode_tables.dart [--check]
///
/// With `--check` it writes nothing and fails when the file is not up to date.
library;

import 'dart:io';

import 'package:code_studio_tools/unicode_tables.dart';

const _target = 'packages/dextmate/lib/src/regex/unicode_data.dart';
const _source = 'upstream_packages/oniguruma/src';

void main(List<String> arguments) {
  final properties = File('$_source/unicode_property_data.c');
  final folds = File('$_source/unicode_fold_data.c');
  if (!properties.existsSync()) {
    stderr.writeln('Run `dart run tools/fetch_upstream.dart` first.');
    exit(1);
  }
  final content = writeUnicodeTables(
    properties: properties.readAsStringSync(),
    folds: folds.readAsStringSync(),
  );
  final target = File(_target);
  if (arguments.contains('--check')) {
    if (target.readAsStringSync() == content) return;
    stderr.writeln('$_target is old: run `dart run tools/unicode_tables.dart`');
    exit(1);
  }
  target.writeAsStringSync(content);
}
