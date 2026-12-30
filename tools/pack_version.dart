/// Writes the version of the packs of `dextmate`, which belongs to its sources.
///
/// Usage: dart run tools/pack_version.dart [--check]
///
/// With `--check` it writes nothing and fails when the file is not up to date.
library;

import 'dart:io';

import 'package:code_studio_tools/pack_version.dart';
import 'package:code_studio_tools/repository.dart';

const _library = 'packages/dextmate/lib/src';
const _target = '$_library/pack_version.dart';

void main(List<String> arguments) {
  final content = writePackVersion({
    for (final file in dartFiles(_library))
      if (file.uri.path case final path when path != _target)
        path: file.readAsStringSync(),
  });
  final target = File(_target);
  if (arguments.contains('--check')) {
    if (target.existsSync() && target.readAsStringSync() == content) return;
    stderr.writeln('$_target is old: run `dart run tools/pack_version.dart`');
    exit(1);
  }
  target.writeAsStringSync(content);
}
