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
    // `tools/mutate.dart` reads there in which scenario a fault hangs.
    expect(result.stderr, 'begins: $name\n');
    expect(result.stdout, name);
    expect(result.exitCode, 1);
  });

  test('runs only the scenarios that it is asked for', () {
    final directory = Directory.systemTemp.createTempSync('replay');
    addTearDown(() => directory.deleteSync(recursive: true));
    const names = ['range', 'position'];
    final cases = File('${directory.path}/cases.jsonl');
    final results = File('${directory.path}/results.jsonl');
    for (final name in names) {
      final scenario = scenarios.firstWhere((it) => it.name == name);
      final inputs = [scenario.generate(Rng.forScenario(1, name))];
      cases.writeAsStringSync('${jsonEncode({name: inputs})}\n', mode: .append);
      // Only the first has the result of upstream.
      final result = name == names.first
          ? runAll(
              jsonDecode(jsonEncode({name: inputs})) as Map<String, Object?>,
            )
          : {
              name: [null],
            };
      results.writeAsStringSync('${jsonEncode(result)}\n', mode: .append);
    }
    ProcessResult replay(List<String> options) => Process.runSync(
      Platform.resolvedExecutable,
      ['bin/replay.dart', cases.path, results.path, ...options],
    );
    expect(replay(['--only=range']).exitCode, 0);
    expect(replay(['--only=range,position']).stdout, 'position');
    expect(replay(['--first=position']).stdout, 'position');
    expect(replay(['--once']).exitCode, isNot(0));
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
