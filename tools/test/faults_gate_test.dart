// The gates are shell scripts, which CI runs on Linux.
@TestOn('posix')
library;

import 'dart:io';

import 'package:test/test.dart';

void main() {
  late Directory directory;
  setUp(() => directory = Directory.systemTemp.createTempSync('faults_gate'));
  tearDown(() => directory.deleteSync(recursive: true));

  /// Whether the gate passes. A [planned] of null means that there is no list,
  /// an [earlier] of null that the plan left out nothing.
  bool passes({
    required String plan,
    required String faults,
    List<String>? planned,
    List<List<String>> tried = const [],
    List<String>? earlier,
  }) {
    String lines(List<String> faults) =>
        [for (final fault in faults) '$fault\n'].join();
    if (planned != null) {
      File('${directory.path}/planned.txt').writeAsStringSync(lines(planned));
    }
    for (final (i, part) in tried.indexed) {
      File('${directory.path}/tried-$i.txt').writeAsStringSync(lines(part));
    }
    if (earlier != null) {
      File('${directory.path}/caught/caught-earlier.tsv')
        ..parent.createSync()
        ..writeAsStringSync(
          lines([for (final fault in earlier) '$fault\tcode\tby\tround']),
        );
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

  group('with faults that an earlier round caught', () {
    // The first two columns of a record are the line of a plan.
    const a = 'a.dart\tf: 1 => 2 #1', b = 'b.dart\tf: 1 => 2 #1';

    test('passes when they and those tried now are the plan', () {
      expect(
        passes(
          plan: 'success',
          faults: 'success',
          planned: [a, b],
          tried: [
            [b],
          ],
          earlier: [a],
        ),
        isTrue,
      );
    });

    test('passes without fault jobs only when they are the whole plan', () {
      bool skipped(List<String> earlier) => passes(
        plan: 'success',
        faults: 'skipped',
        planned: [a, b],
        earlier: earlier,
      );
      expect(skipped([b, a]), isTrue);
      expect(skipped([a]), isFalse);
      expect(skipped([]), isFalse);
      expect(skipped([a, b, b]), isFalse);
    });

    test('fails when one is missing, there twice or not planned', () {
      for (final (tried, earlier) in [
        (<String>[], [a]),
        ([a], <String>[]),
        ([a, b], [a]),
        ([b], [a, a]),
        ([b], ['c.dart\tf: 1 => 2 #1']),
      ]) {
        expect(
          passes(
            plan: 'success',
            faults: 'success',
            planned: [a, b],
            tried: [tried],
            earlier: earlier,
          ),
          isFalse,
          reason: '$tried $earlier',
        );
      }
    });

    test('fails when a fault job failed', () {
      expect(
        passes(
          plan: 'success',
          faults: 'failure',
          planned: [a, b],
          tried: [
            [b],
          ],
          earlier: [a],
        ),
        isFalse,
      );
    });
  });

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
