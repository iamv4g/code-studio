@TestOn('vm')
library;

import 'dart:io';

import 'package:dextmate/dextmate.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  setUp(() => directory = Directory.systemTemp.createTempSync('dextmate'));
  tearDown(() => directory.deleteSync(recursive: true));

  // `dart test` runs in the package, `tools/mutate.dart` in the root.
  final program = [
    'bin/dextmate.dart',
    'packages/dextmate/bin/dextmate.dart',
  ].firstWhere((path) => File(path).existsSync());

  (int, String) run(List<String> arguments) {
    final result = Process.runSync(Platform.resolvedExecutable, [
      program,
      ...arguments,
    ]);
    return (result.exitCode, '${result.stderr}'.trim());
  }

  test('packs a file', () {
    const text = '{"patterns": [{"match": "é"}]}';
    final input = File('${directory.path}/a b.json')..writeAsStringSync(text);
    final output = File('${directory.path}/a=b');
    expect(run(['--input=${input.path}', '--output=${output.path}']), (0, ''));
    expect(output.readAsBytesSync(), packGrammar(text));
  });

  test('says what is wrong', () {
    final input = File('${directory.path}/a')..writeAsStringSync('{');
    final output = '${directory.path}/b';
    const usage = 'Usage: dart run dextmate --input=FILE --output=FILE';
    expect(run([]), (64, usage));
    expect(run(['--input=a']), (64, usage));
    expect(run(['a']), (64, 'Unknown argument a. $usage'));
    final (code, message) = run(['--input=${input.path}', '--output=$output']);
    expect(code, 65);
    expect(message, startsWith('${input.path}: The grammar is not valid: '));
    expect(run(['--input=$output', '--output=$output']).$1, 66);
    expect(File(output).existsSync(), isFalse);
  });
}
