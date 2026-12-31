/// Writes the order of all characters for `donaco`, from the data of Unicode.
///
/// VS Code sorts lines with the ICU of its browser, whose version has the same
/// data. So lines get the same order, on each platform and without the ICU of the
/// system, which a Dart program cannot ask.
///
/// It also writes which characters this version of Unicode has, for the comparison
/// with upstream in a Node that has another one.
///
/// Usage: dart run tools/collation_table.dart [--check]
///
/// With `--check` it writes nothing and fails when a file is not up to date.
library;

import 'dart:io';

import 'package:code_studio_tools/collation_table.dart';

const _target = 'packages/donaco/lib/src/base/common/collation_data.dart';
const _assigned = 'parity/lib/assigned_characters.dart';
const _keys = 'upstream_packages/cldr/common/uca/allkeys_CLDR.txt';
const _characters =
    'upstream_packages/icu/icu4c/source/data/unidata/UnicodeData.txt';

void main(List<String> arguments) {
  final [keys, characters] = [File(_keys), File(_characters)];
  if (!keys.existsSync() || !characters.existsSync()) {
    stderr.writeln('Run `dart run tools/fetch_upstream.dart` first.');
    exit(1);
  }
  final [order, assigned] = [
    for (final write in [writeCollationTable, writeAssignedCharacters])
      write(
        keys: keys.readAsStringSync(),
        characters: characters.readAsStringSync(),
      ),
  ];
  for (final (path, content) in [(_target, order), (_assigned, assigned)]) {
    final target = File(path);
    if (!arguments.contains('--check')) {
      target.writeAsStringSync(content);
    } else if (!target.existsSync() || target.readAsStringSync() != content) {
      stderr.writeln('$path is old: run `dart run tools/collation_table.dart`');
      exitCode = 1;
    }
  }
}
