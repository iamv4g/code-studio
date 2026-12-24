import 'dart:io';

import 'package:test/test.dart';

void main() {
  late Directory directory;
  setUp(() => directory = Directory.systemTemp.createTempSync('faults_gate'));
  tearDown(() => directory.deleteSync(recursive: true));

  /// Whether the gate passes. A [planned] of null means that there is no list.
  bool passes({
    required String plan,
    required String faults,
    List<String>? planned,
    List<List<String>> tried = const [],
  }) {
    String lines(List<String> faults) =>
        [for (final fault in faults) '$fault\n'].join();
    if (planned != null) {
      File('${directory.path}/planned.txt').writeAsStringSync(lines(planned));
    }
    for (final (i, part) in tried.indexed) {
      File('${directory.path}/tried-$i.txt').writeAsStringSync(lines(part));
    }
    final script = [
      'tools/faults_gate.sh',
      'faults_gate.sh',
    ].firstWhere((path) => File(path).existsSync());
    final result = Process.runSync(
      'bash',
      [script, directory.path],
      environment: {'PLAN': plan, 'FAULTS': faults},
    );
    return result.exitCode == 0;
  }

  test('passes when each planned fault was tried once', () {
    expect(
      passes(
        plan: 'success',
        faults: 'success',
        planned: ['a', 'b', 'c'],
        tried: [
          ['c'],
          ['a', 'b'],
        ],
      ),
      isTrue,
    );
  });

  test('passes without fault jobs only when the plan has no faults', () {
    expect(passes(plan: 'success', faults: 'skipped', planned: []), isTrue);
    expect(passes(plan: 'success', faults: 'skipped', planned: ['a']), isFalse);
    expect(passes(plan: 'success', faults: 'success', planned: []), isFalse);
  });

  for (final result in ['failure', 'cancelled', 'skipped', '']) {
    test('fails when the result of the plan is "$result"', () {
      expect(passes(plan: result, faults: 'skipped'), isFalse);
    });

    test(
      'fails when the result of the plan is "$result" with an empty list',
      () {
        expect(passes(plan: result, faults: 'skipped', planned: []), isFalse);
      },
    );

    test('fails when the result of the fault jobs is "$result"', () {
      expect(
        passes(
          plan: 'success',
          faults: result,
          planned: ['a'],
          tried: [
            ['a'],
          ],
        ),
        isFalse,
      );
    });
  }

  test('fails without the list of the plan', () {
    expect(passes(plan: 'success', faults: 'skipped'), isFalse);
  });

  test('fails when a fault was not tried, tried twice or not planned', () {
    for (final tried in [
      <List<String>>[],
      [
        ['a'],
      ],
      [
        ['a', 'b'],
        ['b'],
      ],
      [
        ['a', 'c'],
      ],
    ]) {
      expect(
        passes(
          plan: 'success',
          faults: 'success',
          planned: ['a', 'b'],
          tried: tried,
        ),
        isFalse,
        reason: '$tried',
      );
      for (final file in directory.listSync()) {
        file.deleteSync();
      }
    }
  });
}
