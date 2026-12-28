// The gates are shell scripts, which CI runs on Linux.
@TestOn('posix')
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

String _script(String name) =>
    ['tools/$name', name].firstWhere((path) => File(path).existsSync());

void main() {
  group('the gate for macOS', () {
    bool passes({
      String plan = 'success',
      String wanted = 'true',
      required String macos,
      String missedJob = 'skipped',
      String missed = '',
      String intel = 'skipped',
    }) {
      final result = Process.runSync(
        'bash',
        [_script('macos_gate.sh')],
        environment: {
          'PLAN': plan,
          'WANTED': wanted,
          'MACOS': macos,
          'MISSED_JOB': missedJob,
          'MISSED': missed,
          'INTEL': intel,
        },
      );
      return result.exitCode == 0;
    }

    const results = ['success', 'failure', 'cancelled', 'abandoned', 'skipped'];

    test('needs no tests only when the plan says so', () {
      expect(passes(wanted: 'false', macos: 'skipped'), isTrue);
      expect(passes(wanted: 'true', macos: 'skipped'), isFalse);
      expect(passes(wanted: '', macos: 'skipped'), isFalse);
      expect(passes(wanted: 'false', macos: 'failure'), isFalse);
      for (final plan in results.skip(1)) {
        expect(passes(plan: plan, macos: 'success'), isFalse);
        expect(passes(plan: plan, wanted: '', macos: 'skipped'), isFalse);
      }
    });

    test('passes when the tests did', () {
      expect(passes(macos: 'success'), isTrue);
    });

    test('passes with what GitHub said of the first job that was missed', () {
      bool missed({required String intel}) => passes(
        macos: 'abandoned',
        missedJob: 'success',
        missed: 'true',
        intel: intel,
      );
      expect(missed(intel: 'success'), isTrue);
      expect(missed(intel: 'abandoned'), isFalse);
    });

    test('takes Intel only for a job that no machine took', () {
      for (final macos in results.skip(1)) {
        for (final missedJob in results) {
          for (final missed in ['true', 'false', '']) {
            for (final intel in results) {
              expect(
                passes(
                  macos: macos,
                  missedJob: missedJob,
                  missed: missed,
                  intel: intel,
                ),
                (macos == 'abandoned' || macos == 'cancelled') &&
                    missedJob == 'success' &&
                    missed == 'true' &&
                    intel == 'success',
                reason: '$macos, $missedJob, $missed, $intel',
              );
            }
          }
        }
      }
    });
  });

  group('a job for macOS', () {
    late Directory directory;
    setUp(() => directory = Directory.systemTemp.createTempSync('missed'));
    tearDown(() => directory.deleteSync(recursive: true));

    const note =
        'The job was not acquired by Runner of type hosted even after multiple '
        'attempts';

    /// What the script says of a job, with an answer in place of GitHub's.
    String isMissed({
      String conclusion = 'cancelled',
      String? runner = '',
      List<String> steps = const [],
      List<String> notes = const [note],
    }) {
      final answers = {
        'jobs': {
          'jobs': [
            {
              'id': 1,
              'name': 'fonaco',
              'conclusion': 'success',
              'steps': const <Object>[],
            },
            {
              'id': 2,
              'name': 'fonaco (macOS)',
              'conclusion': conclusion,
              'runner_name': runner,
              'steps': [
                for (final step in steps) {'name': step},
              ],
            },
          ],
        },
        'annotations': [
          for (final note in notes) {'message': note},
        ],
      };
      for (final MapEntry(key: name, value: answer) in answers.entries) {
        File('${directory.path}/$name').writeAsStringSync(jsonEncode(answer));
      }
      final gh = File('${directory.path}/gh')
        ..writeAsStringSync('''
#!/bin/bash
case \$2 in
  repos/a/b/actions/runs/7/attempts/3/jobs*) file=jobs ;;
  repos/a/b/check-runs/2/annotations) file=annotations ;;
  *) exit 1 ;;
esac
jq -r "\$4" "${directory.path}/\$file"
''');
      Process.runSync('chmod', ['+x', gh.path]);
      final result = Process.runSync(
        'bash',
        [_script('macos_missed.sh'), 'a/b', '7', '3'],
        environment: {
          'PATH': '${directory.path}:${Platform.environment['PATH']}',
        },
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return (result.stdout as String).trim();
    }

    test('was missed when GitHub says that no machine took it', () {
      expect(isMissed(), 'true');
      expect(isMissed(runner: null, notes: ['Longer queues.', note]), 'true');
    });

    test('was not missed when a machine had begun, or for another reason', () {
      expect(isMissed(runner: 'GitHub Actions 12'), 'false');
      expect(isMissed(steps: ['Set up job']), 'false');
      expect(isMissed(conclusion: 'failure'), 'false');
      expect(isMissed(conclusion: 'success'), 'false');
      expect(isMissed(notes: []), 'false');
      expect(isMissed(notes: ['The run was canceled.']), 'false');
    });
  });
}
