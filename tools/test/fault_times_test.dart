import 'dart:io';
import 'dart:math';

import 'package:code_studio_tools/fault_times.dart';
import 'package:code_studio_tools/mutants.dart';
import 'package:test/test.dart';

void main() {
  int secondsFor(FaultTimes times, String file) =>
      times.secondsFor(file, hasRow: false);

  /// The faults of each of [count] parts, divided by [times].
  List<List<(String, int)>> divide(
    List<(String, int)> faults,
    int count,
    FaultTimes times,
  ) => [
    for (var i = 1; i <= count; i++)
      Part(i, count).of(
        faults,
        cost: (fault) => times.secondsFor(fault.$1, hasRow: fault.$2 == 0),
      ),
  ];

  List<(String, int)> faultsOf(Map<String, int> files) => [
    for (final MapEntry(key: file, value: count) in files.entries)
      for (var i = 1; i <= count; i++) (file, i),
  ];

  test('each fault is in one part, whatever the table says', () {
    final faults = faultsOf({'a': 40, 'new': 25, 'b': 3, 'c': 130});
    for (final table in [
      '',
      '# only a comment\n',
      'a\t3\nb\t47\nc\t1\n',
      // A file that is gone, and one that costs nothing
      'gone\t500\na\t0\n',
    ]) {
      for (var count = 1; count <= 50; count++) {
        final parts = divide(faults, count, FaultTimes.parse(table));
        expect(parts.expand((part) => part), faults, reason: '$count: $table');
      }
    }
  });

  test('each fault is in one part with random times', () {
    final random = Random(1);
    for (var round = 0; round < 200; round++) {
      final length = random.nextInt(300), rows = random.nextInt(12);
      final faults = [
        for (var i = 0; i < length; i++)
          ('${random.nextInt(9)}', random.nextInt(20)),
      ];
      final times = FaultTimes({
        for (var i = 0; i < rows; i++) '$i': random.nextInt(60),
      });
      expect(
        divide(faults, 1 + random.nextInt(48), times).expand((part) => part),
        faults,
      );
    }
  });

  test('a file that takes long lies in several parts', () {
    final parts = divide(
      faultsOf({'quick': 100, 'slow': 100}),
      4,
      FaultTimes.parse('quick\t10\nslow\t30\n'),
    );
    expect([for (final part in parts) part.length], [100, 33, 33, 34]);
  });

  test('knows the speed of a machine by either step without a fault', () {
    String log(String step, int seconds) =>
        '2027-01-02T01:00:00.0Z The step "$step" takes $seconds s.\n'
        '2027-01-02T01:00:00.0Z packages/a.dart: begins.\n'
        '2027-01-02T02:00:00.0Z packages/a.dart: 100 faults, 100 found by parity, '
        '0 by tests, 0 timed out, 0 did not compile, 0 survived (0 unexplained).\n';
    for (final step in ['all stored inputs', 'first inputs of each scenario']) {
      final table = FaultTimes.tableOf([
        log(step, 50),
        log(step, 50),
        // Half as fast
        log(step, 100),
      ], source: '');
      expect(table, contains('packages/a.dart\t30'), reason: step);
    }
  });

  test('a file without a row takes as long as most others', () {
    final times = FaultTimes.parse('# a\t1\na\t30\n');
    expect(secondsFor(times, 'a'), 30);
    expect(secondsFor(times, '# a'), secondsFor(times, 'another'));
    expect(secondsFor(times, 'another'), inInclusiveRange(5, 25));
    expect(
      times.secondsFor('a', hasRow: true),
      greaterThan(secondsFor(times, 'a')),
    );
  });

  test('the table comes from the logs of the parts', () {
    String result(String file, int faults, int survived, int unexplained) =>
        '$file: $faults faults, 9 found by parity, 9 by tests, 0 timed out, '
        '0 did not compile, $survived survived ($unexplained unexplained).';
    String log(List<(String, String)> lines) =>
        [for (final (time, text) in lines) '2026-12-28T${time}Z $text\r']
            .join('\n');
    final table = FaultTimes.tableOf([
      log([
        ('01:00:00.0000000', result('packages/before.dart', 9, 0, 0)),
        ('01:02:00.0000000', 'The step "all stored inputs" takes 480 s.'),
        // What came before belongs to no file.
        ('01:10:00.0000000', 'packages/z.dart: begins.'),
        ('01:15:00.0000000', '  40 of 100 tried, the last at line 7'),
        ('01:50:00.0000000', result('packages/z.dart', 100, 0, 0)),
        // As long as others
        ('02:08:20.0000000', result('packages/usual.dart', 100, 0, 0)),
        // The one with a row takes 45 seconds, the others 1 second each.
        ('02:10:45.0000000', result('packages/a.dart', 101, 2, 1)),
        // Of many scenarios, with a row: 140 seconds.
        ('02:14:45.0000000', result('packages/donaco/b.dart', 101, 1, 0)),
        ('02:20:00.0000000', 'packages/open.dart: begins.'),
        ('02:21:00.0000000', '  survived: packages/open.dart:7 f: 1 => 2 #1'),
        ('02:25:00.0000000', '  5 of 90 tried, the last at line 7'),
        // Stopped here, with 10 faults in 10 minutes.
        ('02:30:00.0000000', '  10 of 90 tried, the last at line 9'),
        ('02:34:00.0000000', '##[error]The operation was canceled.'),
      ]),
      // Another part of a file; the times count together.
      '\uFEFF${log([('05:00:00.0000000', 'packages/z.dart: begins.'), ('05:10:00.0000000', result('packages/z.dart', 100, 0, 0))])}',
    ], source: 'From a test.');
    expect(table.split('\n'), [
      allOf(startsWith('# '), endsWith(' From a test.')),
      'packages/a.dart\t1',
      'packages/donaco/b.dart\t1',
      'packages/open.dart\t60',
      'packages/z.dart\t15',
      '',
    ]);
    expect(secondsFor(FaultTimes.parse(table), 'packages/z.dart'), 15);
  });

  test('a file does not count as slow because its machine is', () {
    String log(String file, int allInputs, int minutes) =>
        '2026-12-31T01:00:00.0Z The step "all stored inputs" takes $allInputs s.\n'
        '2026-12-31T01:00:00.0Z packages/$file.dart: begins.\n'
        '2026-12-31T01:$minutes:00.0Z packages/$file.dart: 100 faults, 100 found '
        'by parity, 0 by tests, 0 timed out, 0 did not compile, 0 survived '
        '(0 unexplained).';
    final table = FaultTimes.tableOf([
      log('usual', 500, 50),
      // Of a machine that takes 1.4 times as long, and of a fast one.
      log('slow', 700, 56),
      log('fast', 400, 32),
      log('other', 500, 40),
    ], source: 'From a test.');
    expect(table.split('\n').skip(1), [
      for (final (file, seconds) in [
        ('fast', 24),
        ('other', 24),
        ('slow', 24),
        ('usual', 30),
      ])
        'packages/$file.dart\t$seconds',
      '',
    ]);
  });

  test('the table of the repository can be read', () {
    final lines = File('fault_times.tsv').readAsLinesSync();
    expect(lines.first, startsWith('# '));
    for (final line in lines.skip(1)) {
      expect(line, matches(r'^packages/\S+\.dart\t[1-9]\d*$'));
    }
  });
}
