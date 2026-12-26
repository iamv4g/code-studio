import 'dart:io';

import 'package:code_studio_tools/test_report.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  setUp(() => directory = Directory('.dart_tool').createTempSync('report'));
  tearDown(() => directory.deleteSync(recursive: true));

  test('finds the files in which a test failed', () {
    expect(
      readFailedFiles([
        'Waiting for another flutter command to release the startup lock...',
        for (final id in [0, 1, 2, 3]) ...[
          '{"type":"suite","suite":{"id":$id,"path":"$id.dart"}}',
          '{"type":"testStart","test":{"id":1$id,"suiteID":$id}}',
          if (id == 1) '{"type":"error","testID":1$id}',
          if (id < 3) '{"type":"testDone","testID":1$id}',
          // Something that the test had started failed later.
          if (id == 2) '{"type":"error","testID":1$id}',
        ],
      ]),
      isA<({Set<String> failed, Set<String> unfinished})>()
          .having((it) => it.failed, 'failed', {'1.dart', '2.dart'})
          .having((it) => it.unfinished, 'unfinished', {'3.dart'}),
    );
  });

  test('finds the failures in a real report', () {
    final file = File('${directory.path}/failing_test.dart')
      ..writeAsStringSync('''
import 'package:test/test.dart';

void main() {
  test('passes', () {});
  test('fails', () => fail(''));
}
''');
    final result = Process.runSync('dart', [
      'test',
      '--reporter=json',
      file.path,
    ]);
    final (:failed, :unfinished) = readFailedFiles(
      (result.stdout as String).split('\n'),
    );
    expect(failed.single, endsWith('failing_test.dart'));
    expect(unfinished, isEmpty);
  });

  test('reads the tests that passed from a real report', () {
    final file = File('${directory.path}/some_test.dart')
      ..writeAsStringSync('''
import 'package:test/test.dart';

void main() {
  test('alone', () {});
  group('outer', () {
    for (final i in [1, 2]) {
      test('made \$i', () {});
    }
    group('inner', () {
      test('outer inner', () {});
      test('twice', () {});
      test('twice', () {});
    });
    group('', () => test('in a group without a name', () {}));
    group('empty', () {});
    test('skipped', () {}, skip: true);
    test('fails', () => fail(''));
  });
  group('skipped', () => test('within', () {}), skip: 'why');
}
''');

    final result = Process.runSync('dart', [
      'test',
      '--reporter=json',
      file.path,
    ]);

    expect(result.exitCode, 1);
    expect(
      readPassedTests((result.stdout as String).split('\n'))
          .map((path, names) => MapEntry(path.split('/').last, names)),
      {
        'some_test.dart': [
          'alone',
          'made 1',
          'made 2',
          'outer inner',
          'twice',
          'twice',
          'in a group without a name',
        ],
      },
    );
  });
}
