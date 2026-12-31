// The gates are shell scripts, which CI runs on Linux.
@TestOn('posix')
library;

import 'dart:io';

import 'package:test/test.dart';

String _script(String name) =>
    ['tools/$name', name].firstWhere((path) => File(path).existsSync());

void main() {
  group('the gate for Windows', () {
    ProcessResult run({
      String plan = 'success',
      String wanted = 'true',
      required String windows,
    }) => Process.runSync(
      'bash',
      [_script('windows_gate.sh')],
      environment: {'PLAN': plan, 'WANTED': wanted, 'WINDOWS': windows},
    );

    // An empty one is what GitHub gives for a job that is not in `needs`.
    const results = [
      'success',
      'failure',
      'cancelled',
      'abandoned',
      'skipped',
      '',
    ];

    test(
      'passes only with a success that was wanted or a skip that was not',
      () {
        for (final plan in results) {
          for (final wanted in ['true', 'false', '']) {
            for (final windows in results) {
              expect(
                run(plan: plan, wanted: wanted, windows: windows).exitCode == 0,
                plan == 'success' &&
                    (wanted == 'true' && windows == 'success' ||
                        wanted == 'false' && windows == 'skipped'),
                reason: 'plan $plan, wanted $wanted, Windows $windows',
              );
            }
          }
        }
      },
    );

    test('says what to do about a job that did not end', () {
      for (final windows in results) {
        expect(
          run(windows: windows).stdout,
          windows == 'abandoned' || windows == 'cancelled'
              ? contains('not acquired by Runner')
              : isNot(contains('::error')),
          reason: windows,
        );
      }
    });

    test('fails when a value was not given', () {
      final result = Process.runSync(
        'bash',
        [_script('windows_gate.sh')],
        environment: {'PLAN': 'success', 'WANTED': 'true'},
      );
      expect(result.exitCode, isNot(0));
    });
  });
}
