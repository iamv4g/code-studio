import 'dart:convert';
import 'dart:io';

import 'package:code_studio_parity/batches.dart';
import 'package:code_studio_parity/compare.dart';
import 'package:code_studio_parity/scenario.dart';
import 'package:test/test.dart';

class _Counter(@override final String name) extends Scenario {
  @override
  Object? generate(Rng rng) => rng.below(1000);

  @override
  Object? run(Object? input) => input;
}

void main() {
  late Directory directory;
  setUp(() => directory = Directory.systemTemp.createTempSync('batches'));
  tearDown(() => directory.deleteSync(recursive: true));

  test('splits the inputs without changing them', () {
    final batches = [
      ...generateBatches([
        (_Counter('a'), Rng(1)),
        (_Counter('b'), Rng(2)),
      ], 2500),
    ];
    expect(
      [for (final batch in batches) (batch.values.single! as List).length],
      [1000, 1000, 500, 1000, 1000, 500],
    );
    expect(
      [for (final batch in batches) ...batch.values.single! as List<Object?>],
      [
        for (final rng in [Rng(1), Rng(2)])
          for (var i = 0; i < 2500; i++) rng.below(1000),
      ],
    );
  });

  test('the next round goes on with the sequence of each scenario', () {
    List<Object?> inputs(List<int> rounds) {
      final sequences = [
        for (final name in ['a', 'b'])
          (_Counter(name), Rng.forScenario(1, name)),
      ];
      final found = <String, List<Object?>>{};
      for (final count in rounds) {
        for (final batch in generateBatches(sequences, count)) {
          for (final MapEntry(:key, :value) in batch.entries) {
            found.putIfAbsent(key, () => []).addAll(value! as List<Object?>);
          }
        }
      }
      return [found['a'], found['b']];
    }

    expect(inputs([1500, 1500]), inputs([3000]));
  });

  test('the parts have the inputs of the whole run, each once', () {
    List<String> run(int count, String part) {
      final sequences = [
        for (final name in ['a', 'b'])
          (_Counter(name), Rng.forScenario(1, name)),
      ];
      return [
        // Two rounds, as for more inputs than fit into the files at once.
        for (var round = 0; round < 2; round++)
          for (final batch in generateBatches(
            sequences,
            count,
            part: .parse(part),
          ))
            jsonEncode(batch),
      ];
    }

    for (final count in [500, 4500, 20000]) {
      final parts = [for (var i = 1; i <= 4; i++) ...run(count, '$i/4')];
      expect(parts..sort(), run(count, '1/1')..sort());
    }
    expect(run(20000, '1/4'), hasLength(2 * 2 * 5));
  });

  test('each of several things is in exactly one part', () {
    const all = ['a', 'b', 'c', 'd', 'e', 'f', 'g'];
    final parts = [for (var i = 1; i <= 3; i++) Part.parse('$i/3').of(all)];
    expect(parts, [
      [(0, 'a'), (3, 'd'), (6, 'g')],
      [(1, 'b'), (4, 'e')],
      [(2, 'c'), (5, 'f')],
    ]);
    expect(const Part.whole().of(all), [...all.indexed]);
  });

  test('refuses a part that does not exist', () {
    for (final part in ['0/4', '5/4', '1', 'a/4']) {
      expect(() => Part.parse(part), throwsA(anything), reason: part);
    }
  });

  /// Runs the function [run] of JavaScript for each line of the file [cases].
  Future<ProcessResult> runBatches(String cases, String results, String run) {
    final program = File('${directory.path}/run.mjs')
      ..writeAsStringSync(
        'import { runBatches } from '
        '${jsonEncode('${File('batches.mjs').absolute.uri}')};\n'
        'await runBatches(...process.argv.slice(2), $run);\n',
      );
    return Process.run('node', [program.path, cases, results]);
  }

  test('reads back what it wrote', () async {
    final batches = [
      {
        'a': ['\n\r\u2028', 1],
      },
      {'b': <Object?>[]},
    ];
    final path = '${directory.path}/a';
    writeBatches(path, batches);
    expect(await readBatches([path, path]).toList(), [
      for (final batch in batches) [batch, batch],
    ]);
  });

  test(
    'JavaScript reads what Dart wrote, also over the end of a piece',
    () async {
      final batches = [
        {
          'a': ['\n\r\u2028', 1],
        },
        // Longer than the pieces of 1 MiB, which end within a character here.
        {
          'b': ['\u20AC' * 1000000, 'x' * 3000000],
        },
        {'c': <Object?>[]},
      ];
      final (cases, results) = ('${directory.path}/a', '${directory.path}/b');
      writeBatches(cases, batches);
      final result = await runBatches(cases, results, '(line) => line');
      expect(result.stderr, isEmpty);
      expect(
        File(results).readAsStringSync() == File(cases).readAsStringSync(),
        isTrue,
      );
    },
  );

  test('JavaScript keeps the order when a line takes longer', () async {
    final (cases, results) = ('${directory.path}/a', '${directory.path}/b');
    // More lines than processes may have at once, and the first is the last ready.
    final count = 5 * Platform.numberOfProcessors;
    File(cases).writeAsStringSync(
      [for (var i = 0; i < count; i++) '${i == 0 ? 500 : i * 7 % 5}\n'].join(),
    );
    final result = await runBatches(
      cases,
      results,
      '(line) => new Promise((done) => setTimeout(() => done(line), +line))',
    );
    expect(result.stderr, isEmpty);
    expect(File(results).readAsStringSync(), File(cases).readAsStringSync());
  });

  test('JavaScript runs lines side by side', () async {
    final (cases, results) = ('${directory.path}/a', '${directory.path}/b');
    File(cases).writeAsStringSync('1\n2\n');
    final result = await runBatches(
      cases,
      results,
      '(line) => new Promise((done) => setTimeout(() => done(process.pid), 200))',
    );
    expect(result.stderr, isEmpty);
    expect(File(results).readAsLinesSync().toSet(), hasLength(2));
  });

  test('JavaScript fails when a line does, and does not wait', () async {
    final (cases, results) = ('${directory.path}/a', '${directory.path}/b');
    for (final failure in ["throw new Error('no')", 'process.exit(0)']) {
      // The first line never ends.
      File(cases).writeAsStringSync('1\n2\n3\n');
      final result = await runBatches(
        cases,
        results,
        '(line) => { while (line === "1"); if (line === "2") { $failure; } return line; }',
      );
      expect(result.exitCode, 1, reason: failure);
      expect(result.stderr, contains('A process that ran batches ended'));
    }
  });

  test('JavaScript fails when something fails after the last result', () async {
    final (cases, results) = ('${directory.path}/a', '${directory.path}/b');
    File(cases).writeAsStringSync('1\n');
    final result = await runBatches(
      cases,
      results,
      "(line) => { setTimeout(() => { throw new Error('late'); }, 200); return line; }",
    );
    expect(result.exitCode, 1);
    expect(result.stderr, contains('late'));
  });

  test('a file that ends early is an error', () {
    final (short, long) = ('${directory.path}/a', '${directory.path}/b');
    writeBatches(short, [{}]);
    writeBatches(long, [{}, {}]);
    expect(readBatches([short, long]).toList(), throwsFormatException);
    expect(readBatches([long, short]).toList(), throwsFormatException);
  });

  test('merges the mismatches of a scenario', () {
    Mismatch mismatch(String scenario, String input, int count) =>
        (scenario: scenario, input: input, detail: 'of $input', count: count);
    expect(
      mergeMismatches([
        mismatch('a', '[1,2]', 2),
        mismatch('b', '[3]', 1),
        mismatch('a', '[1]', 3),
        mismatch('a', '[1,2,3]', 1),
      ]),
      [mismatch('a', '[1]', 6), mismatch('b', '[3]', 1)],
    );
  });
}
