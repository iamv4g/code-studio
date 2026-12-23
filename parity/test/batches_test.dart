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
      ...generateBatches([_Counter('a'), _Counter('b')], Rng(1), 2500),
    ];
    expect(
      [for (final batch in batches) (batch.values.single! as List).length],
      [1000, 1000, 500, 1000, 1000, 500],
    );
    final rng = Rng(1);
    expect(
      [for (final batch in batches) ...batch.values.single! as List<Object?>],
      [for (var i = 0; i < 5000; i++) rng.below(1000)],
    );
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
