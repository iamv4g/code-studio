import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:code_studio_parity/scenario.dart';
import 'package:code_studio_parity/scenarios.dart';
import 'package:test/test.dart';

void main() {
  test('prints only the name of the scenario, whatever the port logs', () {
    const name = 'textModel';
    final directory = Directory.systemTemp.createTempSync('replay');
    addTearDown(() => directory.deleteSync(recursive: true));
    String write(String file, Object? results) => (File(
      '${directory.path}/$file',
    )..writeAsStringSync('${jsonEncode({name: results})}\n')).path;

    // Another result than that of upstream, so that it stops there.
    final result = Process.runSync(Platform.resolvedExecutable, [
      'bin/replay.dart',
      write('cases.jsonl', [_findInputWithLog(name)]),
      write('results.jsonl', [null]),
    ]);
    expect(result.stderr, isEmpty);
    expect(result.stdout, name);
    expect(result.exitCode, 1);
  });
}

/// The first input of the scenario [name] with which the port prints something.
Object? _findInputWithLog(String name) {
  final scenario = scenarios.firstWhere((it) => it.name == name);
  final rng = Rng.forScenario(1, name);
  for (var i = 0; i < 5000; i++) {
    final input = scenario.generate(rng);
    var logs = false;
    runZoned(
      () => scenario.run(jsonDecode(jsonEncode(input))),
      zoneSpecification: ZoneSpecification(print: (_, _, _, _) => logs = true),
    );
    if (logs) return input;
  }
  throw StateError('No input of $name logs something any more');
}
