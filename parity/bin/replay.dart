/// Compares the port on the VM with stored upstream results.
///
/// `tools/mutate.dart` uses it to try many versions of the port quickly. It
/// stops at the first difference.
///
/// Usage: dart parity/bin/replay.dart CASES.jsonl RESULTS.jsonl
library;

import 'dart:convert';
import 'dart:io';

import 'package:code_studio_parity/batches.dart';
import 'package:code_studio_parity/compare.dart';
import 'package:code_studio_parity/scenarios.dart';

Future<void> main(List<String> arguments) async {
  await for (final [cases, expected] in readBatches(arguments)) {
    final actual =
        jsonDecode(jsonEncode(runAll(cases))) as Map<String, Object?>;
    if (compareResults(cases, expected, actual).isNotEmpty) exit(1);
  }
}
