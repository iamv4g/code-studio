/// Compares the port on the VM with stored upstream results.
///
/// `tools/mutate.dart` uses it to try many versions of the port quickly. It
/// stops at the first difference and prints the name of its scenario.
///
/// Usage: dart parity/bin/replay.dart CASES.jsonl RESULTS.jsonl [SCENARIO]
///
/// With the name of a scenario it reads everything first and tries this one
/// before the others.
library;

import 'dart:convert';
import 'dart:io';

import 'package:code_studio_parity/batches.dart';
import 'package:code_studio_parity/compare.dart';
import 'package:code_studio_parity/scenarios.dart';

Future<void> main(List<String> arguments) async {
  final batches = readBatches(arguments.sublist(0, 2));
  if (arguments.length == 2) {
    await for (final batch in batches) {
      await _check(batch);
    }
    return;
  }
  final all = await batches.toList();
  for (final isFirst in [true, false]) {
    for (final batch in all) {
      if (batch.first.containsKey(arguments[2]) == isFirst) await _check(batch);
    }
  }
}

/// Ends the program at a difference.
Future<void> _check(List<Map<String, Object?>> batch) async {
  final [cases, expected] = batch;
  final actual = jsonDecode(jsonEncode(runAll(cases))) as Map<String, Object?>;
  final mismatches = compareResults(cases, expected, actual);
  if (mismatches.isEmpty) return;
  stdout.write(mismatches.first.scenario);
  await stdout.flush();
  exit(1);
}
