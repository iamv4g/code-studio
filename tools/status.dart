/// Writes `port/STATUS.md` and prints it.
///
/// Usage: dart run tools/status.dart
library;

import 'dart:io';

import 'package:code_studio_tools/ledger.dart';
import 'package:code_studio_tools/repository.dart';

void main() {
  final units = parseUnits(File('port/ledger/units.tsv').readAsStringSync());
  final status = buildStatus(units, readPortedTests());
  File('port/STATUS.md').writeAsStringSync(status);
  stdout.write(status);
}
