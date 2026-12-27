/// Finds which functions of the port each scenario calls with the stored inputs.
///
/// `tools/mutate.dart` uses it, in a copy of the port in which each function sets
/// its mark. It prints a line for each scenario: the name and the numbers of the
/// functions. A result that is not that of upstream ends it.
///
/// Each scenario has an isolate of its own. The port keeps some things once they
/// are made, such as the classes of the characters for some separators. If the
/// scenarios shared them, only the first would call the functions that make them,
/// and a fault there would not be tried with the others that need them.
///
/// Usage: dart parity/bin/called.dart CASES.jsonl RESULTS.jsonl COUNT
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:code_studio_parity/batches.dart';
import 'package:code_studio_parity/compare.dart';
import 'package:code_studio_parity/marks.dart';
import 'package:code_studio_parity/scenarios.dart';

Future<void> main(List<String> arguments) async {
  final [cases, results, count] = arguments;
  final scenarios = <String, _Scenario>{};
  await for (final [inputs, expected] in readLines([cases, results])) {
    // A line starts with the name of its scenario.
    final name = inputs.substring(2, inputs.indexOf('":'));
    final scenario = scenarios[name] ??= await _Scenario.start(
      int.parse(count),
    );
    if (await scenario.ask((inputs, expected)) case final String difference) {
      _fail('$name differs: $difference');
    }
  }
  for (final MapEntry(key: name, value: scenario) in scenarios.entries) {
    final marks = await scenario.ask(null) as Uint8List;
    stdout.writeln(
      '$name\t${[for (final (number, mark) in marks.indexed)
        if (mark == 1) number].join(' ')}',
    );
  }
  await stdout.flush();
  exit(0);
}

Never _fail(String message) {
  stderr.writeln(message);
  exit(1);
}

/// The inputs of one scenario and what upstream answers, both as JSON.
typedef _Batch = (String inputs, String expected);

/// Runs one scenario in an isolate, which shares no state with the others.
class _Scenario._(
  final StreamIterator<Object?> _answers,
  final SendPort _port,
) {
  static Future<_Scenario> start(int count) async {
    final receiver = ReceivePort();
    await Isolate.spawn(_serve, (
      receiver.sendPort,
      count,
    ), onError: receiver.sendPort);
    final answers = StreamIterator<Object?>(receiver);
    await answers.moveNext();
    return ._(answers, answers.current! as SendPort);
  }

  /// Returns the first difference of [batch], or null. Without a batch it returns
  /// the marks of all batches before.
  Future<Object?> ask(_Batch? batch) async {
    _port.send(batch);
    await _answers.moveNext();
    // An error that nothing caught comes as a list with the stack trace.
    if (_answers.current case [final String error, final Object? trace]) {
      _fail('$error\n$trace');
    }
    return _answers.current;
  }

  static Future<void> _serve((SendPort, int) start) async {
    final (answers, count) = start;
    clearMarks(count);
    final batches = ReceivePort();
    answers.send(batches.sendPort);
    await for (final batch in batches.cast<_Batch?>()) {
      if (batch == null) {
        answers.send(marks);
        continue;
      }
      final (inputs, expected) = batch;
      final cases = jsonDecode(inputs) as Map<String, Object?>;
      // The port logs some mistakes of an extension.
      final got = runZoned(
        () => jsonEncode(runAll(cases)),
        zoneSpecification: ZoneSpecification(print: (_, _, _, _) {}),
      );
      answers.send(compareTexts(cases, expected, got).firstOrNull?.detail);
    }
  }
}
