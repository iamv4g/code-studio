/// Writes the order of all characters for `donaco`, from the data of Unicode.
///
/// VS Code sorts lines with the ICU of its browser, whose version has the same
/// data. So lines get the same order, on each platform and without the ICU of the
/// system, which a Dart program cannot ask.
///
/// Usage: dart run tools/collation_table.dart [--check]
///
/// With `--check` it writes nothing and fails when the file is not up to date.
library;

import 'dart:io';

import 'package:code_studio_tools/collation_table.dart';

const _target = 'packages/donaco/lib/src/base/common/collation_data.dart';
const _keys = 'upstream_packages/cldr/common/uca/allkeys_CLDR.txt';
const _characters =
    'upstream_packages/icu/icu4c/source/data/unidata/UnicodeData.txt';

void main(List<String> arguments) {
  final [keys, characters] = [File(_keys), File(_characters)];
  if (!keys.existsSync() || !characters.existsSync()) {
    stderr.writeln('Run `dart run tools/fetch_upstream.dart` first.');
    exit(1);
  }
  final content = writeCollationTable(
    keys: keys.readAsStringSync(),
    characters: characters.readAsStringSync(),
  );
  final target = File(_target);
  if (arguments.contains('--check')) {
    if (target.readAsStringSync() == content) return;
    stderr.writeln(
      '$_target is old: run `dart run tools/collation_table.dart`',
    );
    exit(1);
  }
  target.writeAsStringSync(content);
}
