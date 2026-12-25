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

  test('refuses a part that does not exist', () {
    for (final part in ['0/4', '5/4', '1', 'a/4']) {
      expect(() => Part.parse(part), throwsA(anything), reason: part);
    }
  });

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

  test('JavaScript reads what Dart wrote, also over the end of a piece', () async {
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
    final result = await Process.run('node', [
      '--input-type=module',
      '--eval',
      'import { runBatches } from ${jsonEncode('${File('batches.mjs').absolute.uri}')};'
          'await runBatches(...process.argv.slice(1), (line) => line);',
      cases,
      results,
    ]);
    expect(result.stderr, isEmpty);
    expect(
      File(results).readAsStringSync() == File(cases).readAsStringSync(),
      isTrue,
    );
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
