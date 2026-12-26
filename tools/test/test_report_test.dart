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
        for (final (id, result) in ['success', 'failure', 'error'].indexed) ...[
          '{"type":"suite","suite":{"id":$id,"path":"$id.dart"}}',
          '{"type":"testStart","test":{"id":1$id,"suiteID":$id}}',
          '{"type":"testDone","testID":1$id,"result":"$result"}',
        ],
      ]),
      {'1.dart', '2.dart'},
    );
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
