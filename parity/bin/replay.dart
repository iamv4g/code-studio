/// Compares the port on the VM with stored upstream results.
///
/// `tools/mutate.dart` uses it to try many versions of the port quickly.
///
/// Usage: dart parity/bin/replay.dart CASES.json RESULTS.json
library;

import 'dart:convert';
import 'dart:io';

import 'package:code_studio_parity/compare.dart';
import 'package:code_studio_parity/scenarios.dart';

void main(List<String> arguments) {
  final [cases, expected] = [
    for (final path in arguments)
      jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>,
  ];
  final actual = jsonDecode(jsonEncode(runAll(cases))) as Map<String, Object?>;
  if (compareResults(cases, expected, actual).isNotEmpty) exit(1);
}
