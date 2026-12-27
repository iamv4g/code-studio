import 'dart:convert';
import 'dart:io';

import 'package:code_studio_parity/scenario.dart';
import 'package:code_studio_parity/scenarios.dart';
import 'package:test/test.dart';

void main() {
  test('a scenario calls also what another one has made and kept', () {
    // Both need the default expression for a word, which the port makes once.
    const names = ['cursorWords', 'cursorCommands'];
    final directory = Directory.systemTemp.createTempSync('called');
    addTearDown(() => directory.deleteSync(recursive: true));

    final config = jsonDecode(
      File('../.dart_tool/package_config.json').readAsStringSync(),
    ) as Map<String, Object?>;
    for (final package
        in (config['packages']! as List).cast<Map<String, Object?>>()) {
      final root = Directory('../.dart_tool').absolute.uri
          .resolve('${package['rootUri']}');
      package['rootUri'] = '$root';
      if (package['name'] != 'donaco') continue;
      final lib = Directory.fromUri(Uri.parse('$root/lib'));
      for (final file in lib.listSync(recursive: true).whereType<File>()) {
        final target = File(
          '${directory.path}/donaco/lib${file.path.substring(lib.path.length)}',
        )..parent.createSync(recursive: true);
        file.copySync(target.path);
      }
      package['rootUri'] = '${directory.uri}donaco';
    }
    final packages = File('${directory.path}/package_config.json')
      ..writeAsStringSync(jsonEncode(config));

    const function = 'RegExp _createWordRegExp() {';
    final marked = File(
      '${directory.path}/donaco/lib/src/editor/common/core/word_helper.dart',
    );
    final source = marked.readAsStringSync();
    expect(source, contains(function));
    marked.writeAsStringSync(
      "import 'package:code_studio_parity/marks.dart' as \$marks;\n"
      '${source.replaceFirst(function, '$function \$marks.marks[1] = 1;')}',
    );

    final cases = StringBuffer(), results = StringBuffer();
    for (final name in names) {
      final scenario = scenarios.firstWhere((it) => it.name == name);
      final rng = Rng.forScenario(1, name);
      final inputs = [
        for (var i = 0; i < 20; i++)
          jsonDecode(jsonEncode(scenario.generate(rng))),
      ];
      cases.writeln(jsonEncode({name: inputs}));
      results.writeln(jsonEncode(runAll({name: inputs})));
    }
    String write(String file, Object text) =>
        (File('${directory.path}/$file')..writeAsStringSync('$text')).path;

    final result = Process.runSync(Platform.resolvedExecutable, [
      '--packages=${packages.path}',
      'bin/called.dart',
      write('cases.jsonl', cases),
      write('results.jsonl', results),
      '2',
    ]);
    expect(result.stderr, isEmpty);
    expect(result.stdout, [for (final name in names) '$name\t1\n'].join());
  });
}
