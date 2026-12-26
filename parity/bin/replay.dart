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

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:code_studio_parity/batches.dart';
import 'package:code_studio_parity/compare.dart';
import 'package:code_studio_parity/scenarios.dart';

/// The port logs some mistakes of an extension. They would stand before the name.
Future<void> main(List<String> arguments) => runZoned(
  () => _replay(arguments),
  zoneSpecification: ZoneSpecification(print: (_, _, _, _) {}),
);

Future<void> _replay(List<String> arguments) async {
  final batches = readLines(arguments.sublist(0, 2));
  if (arguments.length == 2) {
    await for (final batch in batches) {
      await _check(batch);
    }
    return;
  }
  final all = await batches.toList();
  for (final isFirst in [true, false]) {
    for (final batch in all) {
      // A line starts with the name of its scenario.
      if (batch.first.startsWith('{"${arguments[2]}":') == isFirst) {
        await _check(batch);
      }
    }
  }
}

/// Ends the program at a difference.
Future<void> _check(List<String> batch) async {
  final cases = jsonDecode(batch.first) as Map<String, Object?>;
  final mismatches = compareTexts(cases, batch.last, jsonEncode(runAll(cases)));
  if (mismatches.isEmpty) return;
  stdout.write(mismatches.first.scenario);
  await stdout.flush();
  exit(1);
}
