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
    expect(testsOf(folder), [
      'test/b_test.dart',
      'test/both_test.dart',
      'test/deep/a_test.dart',
      'test/named_test.dart',
      'test/vm_test.dart',
    ]);
    expect(webTestsOf(folder), [
      'test/b_test.dart',
      'test/both_test.dart',
      'test/deep/a_test.dart',
      'test/named_test.dart',
    ]);
  });

  group('a part of the tests', () {
    const packages = {
      'a': ['1', '2', '3', '4', '5'],
      'b': ['1', '2'],
      'c': ['1', '2', '3', '4'],
    };

    test('has each file exactly once, in parts of the same size', () {
      for (var total = 1; total <= 12; total++) {
        final parts = [
          for (var number = 1; number <= total; number++)
            TestPart(number, total).filesOf(packages),
        ];
        for (final MapEntry(key: package, value: files) in packages.entries) {
          expect([
            for (final part in parts) ...part[package]!,
          ], unorderedEquals(files));
        }
        final sizes = [
          for (final part in parts)
            part.values.fold(0, (sum, files) => sum + files.length),
        ]..sort();
        expect(sizes.last - sizes.first, lessThanOrEqualTo(1));
      }
    });

    test('is read from its number and how many there are', () {
      final TestPart(:number, :total) = .parse('2/3');
      expect((number, total), (2, 3));
      for (final text in ['', '2', '0/3', '4/3', '1/0', '-1/3', '1/3/3']) {
        expect(() => TestPart.parse(text), throwsFormatException, reason: text);
      }
    });
  });

  test('finds those of fonaco', () {
    expect(
      webTestsOf(Directory('../packages/fonaco')),
      contains('test/platform/platform_test.dart'),
    );
  });
}
