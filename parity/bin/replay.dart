/// Compares the port on the VM with stored upstream results.
///
/// `tools/mutate.dart` uses it to try many versions of the port quickly.
///
/// Usage: dart parity/bin/replay.dart CASES.json RESULTS.json [LIMIT]
///
/// With LIMIT, only that many inputs per scenario are compared.
library;

import 'dart:convert';
import 'dart:io';

import 'package:code_studio_parity/compare.dart';
import 'package:code_studio_parity/scenarios.dart';

void main(List<String> arguments) {
  final [cases, expected] = [
    for (final path in arguments.take(2))
      _read(path, arguments.length > 2 ? int.parse(arguments[2]) : null),
  ];
  final actual = jsonDecode(jsonEncode(runAll(cases))) as Map<String, Object?>;
  if (compareResults(cases, expected, actual).isNotEmpty) exit(1);
}

Map<String, Object?> _read(String path, int? limit) {
  final content =
      jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;
  if (limit == null) return content;
  return {
    for (final MapEntry(:key, :value) in content.entries)
      key: (value! as List<Object?>).take(limit).toList(),
  };
}
