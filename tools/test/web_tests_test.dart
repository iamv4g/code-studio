@TestOn('vm')
library;

import 'dart:io';

import 'package:code_studio_tools/web_tests.dart';
import 'package:test/test.dart';

void main() {
  test('finds the tests that do not run only on the VM', () {
    final folder = Directory.systemTemp.createTempSync('web-tests-');
    addTearDown(() => folder.deleteSync(recursive: true));
    for (final MapEntry(key: path, value: text) in const {
      'test/b_test.dart': 'void main() {}',
      'test/deep/a_test.dart': "// Upstream: x\n@TestOn('browser')\nlibrary;",
      'test/vm_test.dart': "// Upstream: x\n@TestOn('vm')\nlibrary;",
      'test/both_test.dart': "@TestOn('vm || browser')\nlibrary;",
      'test/named_test.dart': "// not @TestOn('vm')",
      'test/support/helper.dart': '',
      'lib/c_test.dart': '',
    }.entries) {
      File('${folder.path}/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
    }
    expect(webTestsOf(folder), [
      'test/b_test.dart',
      'test/both_test.dart',
      'test/deep/a_test.dart',
      'test/named_test.dart',
    ]);
  });

  test('finds those of fonaco', () {
    expect(
      webTestsOf(Directory('../packages/fonaco')),
      contains('test/platform/platform_test.dart'),
    );
  });
}
