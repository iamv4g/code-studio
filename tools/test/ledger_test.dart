import 'package:code_studio_tools/ledger.dart';
import 'package:test/test.dart';

void main() {
  test('units survive a round trip, sorted', () {
    final content = formatUnits([
      Unit(upstream: 'b.ts', package: 'donaco', status: UnitStatus.todo),
      Unit(
        upstream: 'a.ts',
        package: 'donaco',
        status: UnitStatus.verified,
        dart: 'a.dart',
        tests: 'a_test.dart;b_test.dart',
      ),
    ]);
    final units = parseUnits(content);
    expect(units.map((unit) => unit.upstream), ['a.ts', 'b.ts']);
    expect(units.first.testPaths, ['a_test.dart', 'b_test.dart']);
    expect(formatUnits(units), content);
  });

  group('an excused test that waits for a file', () {
    List<String> problems(String waitsFor) {
      final problems = <String>[];
      parseExcusedTests(
        'upstream\tname\treason\twaits for\na.test.ts\tname\treason$waitsFor\n',
        [
          for (final status in UnitStatus.values)
            Unit(
              upstream: '${status.name}.ts',
              package: 'donaco',
              status: status,
            ),
        ],
        problems,
      );
      return problems;
    }

    test('is fine until the port of the file is complete', () {
      expect(problems(''), isEmpty);
      expect(problems('\ttodo.ts'), isEmpty);
      expect(problems('\tpartial.ts'), isEmpty);
      expect(problems('\tverified.ts'), [
        'excused_tests.tsv: "name" waits for verified.ts, which is verified: '
            'port the test',
      ]);
    });

    test('needs a file that is ported some day', () {
      expect(problems('\tskip.ts').single, contains('is never ported'));
      expect(problems('\tother.ts').single, contains('has no row'));
      expect(problems('\t').single, contains('expected file, name, reason'));
      expect(problems('\ta\tb').single, contains('expected file, name'));
    });
  });

  test('names the files of a unit that do not exist', () {
    Unit unit(String tests) => Unit(
      upstream: 'a.ts',
      package: 'donaco',
      status: UnitStatus.partial,
      dart: 'a.dart',
      tests: tests,
    );
    const files = {'a.dart', 'a_test.dart', 'b_test.dart'};
    expect(
      unit('a_test.dart;b_test.dart').missingFiles(files.contains),
      isEmpty,
    );
    expect(unit('a_test.dart,b_test.dart').missingFiles(files.contains), [
      'a_test.dart,b_test.dart',
    ]);
    expect(unit('').missingFiles((_) => false), ['a.dart']);
  });

  test('a new unit starts as todo unless it is out of scope', () {
    final model = defaultUnit('src/vs/editor/common/model/textModel.ts');
    expect(model.status, UnitStatus.todo);
    expect(model.package, 'donaco');
    expect(
      defaultUnit('src/vs/editor/contrib/find/browser/findModel.ts').package,
      'tbd',
    );
    final ai = defaultUnit(
      'src/vs/editor/contrib/inlineCompletions/browser/a.ts',
    );
    expect(ai.status, UnitStatus.skip);
    expect(ai.note, isNotEmpty);
  });

  test('missing tests respect duplicates and excuses', () {
    expect(missingTests(['a', 'a', 'b', 'c'], ['a', 'b'], ['c']), ['a']);
  });

  test('finds the upstream tests of files outside of the editor', () {
    expect(
      siblingTestOf('src/vs/base/common/charCode.ts'),
      'src/vs/base/test/common/charCode.test.ts',
    );
    expect(
      siblingTestOf('src/vs/platform/undoRedo/common/undoRedoService.ts'),
      'src/vs/platform/undoRedo/test/common/undoRedoService.test.ts',
    );
    expect(siblingTestOf('src/vs/editor/common/core/range.ts'), isNull);
  });

  test('which files of a package have a row', () {
    const package = 'upstream_packages/a/';
    expect(isTrackedSource('${package}src/index.ts'), isTrue);
    expect(isTrackedSource('${package}src/index.d.ts'), isFalse);
    expect(isTrackedSource('${package}src/test/index.test.ts'), isFalse);
    expect(isTrackedSource('${package}src/tests/helper.ts'), isFalse);
    expect(isTrackedSource('${package}main.ts'), isFalse);
    expect(isTrackedSource('src/vs/base/common/a.ts'), isFalse);
    expect(isTrackedSource('src/vs/editor/common/a.ts'), isTrue);
    expect(defaultUnit('${package}src/index.ts').package, 'dextmate');
  });

  test('a finished package has all of its tests', () {
    Unit unit(String upstream, UnitStatus status) =>
        Unit(upstream: upstream, package: 'dextmate', status: status);
    const a = 'upstream_packages/a/src';
    const tests = ['$a/tests/x.test.ts', 'src/vs/base/test/common/x.test.ts'];
    List<String> check(UnitStatus last, [Set<String> declared = const {}]) =>
        checkPackageTests(
          [
            unit('$a/x.ts', UnitStatus.verified),
            unit('$a/y.ts', last),
            unit('upstream_packages/b/src/z.ts', UnitStatus.todo),
          ],
          tests,
          declared,
        );
    expect(check(UnitStatus.verified), [startsWith('$a/tests/x.test.ts: ')]);
    expect(check(UnitStatus.skip), hasLength(1));
    expect(check(UnitStatus.partial), isEmpty);
    expect(check(UnitStatus.todo), isEmpty);
    expect(check(UnitStatus.verified, {tests.first}), isEmpty);
  });

  test('where upstream files are', () {
    expect(upstreamFileOf('src/vs/base/a.ts'), 'upstream/src/vs/base/a.ts');
    expect(
      upstreamFileOf('upstream_packages/vscode-oniguruma/src/index.ts'),
      'upstream_packages/vscode-oniguruma/src/index.ts',
    );
  });

  test('reads the upstream marker', () {
    expect(
      upstreamTestOf('// Upstream: src/vs/editor/test/a.test.ts\n'),
      'src/vs/editor/test/a.test.ts',
    );
    expect(upstreamTestOf('// nothing'), isNull);
  });

  test('a file that ports two upstream files is one unit with all tests', () {
    Unit unit(String upstream, String dart, String tests) => Unit(
      upstream: upstream,
      package: 'donaco',
      status: UnitStatus.verified,
      dart: dart,
      tests: tests,
    );
    final units = oncePerFile([
      unit('a.ts', 'a.dart', 'a_test.dart;both_test.dart'),
      unit('b.ts', 'b.dart', ''),
      unit('aImpl.ts', 'a.dart', 'both_test.dart;impl_test.dart'),
    ]);
    expect(
      [for (final unit in units) (unit.dart, unit.tests)],
      [('a.dart', 'a_test.dart;both_test.dart;impl_test.dart'), ('b.dart', '')],
    );
  });

  test('files that upstream does not have are units with their own test', () {
    final ported = [
      Unit(
        upstream: 'src/vs/base/common/uint.ts',
        package: 'donaco',
        status: UnitStatus.verified,
        dart: 'packages/donaco/lib/src/base/common/uint.dart',
      ),
    ];
    final units = ownUnits(ported, [
      'packages/donaco/lib/donaco.dart',
      'packages/donaco/lib/src/base/common/uint.dart',
      'packages/donaco/lib/src/base/common/reg_exp.dart',
      'packages/donaco/lib/src/base/common/data.dart',
      'packages/donaco/test/base/test/common/reg_exp_test.dart',
      'packages/donaco/lib/src/editor/browser/keys.dart',
      'packages/donaco/test/editor/test/browser/keys_test.dart',
    ]);
    expect(
      [for (final unit in units) (unit.dart, unit.testPaths.join())],
      [
        ('packages/donaco/lib/src/base/common/data.dart', ''),
        (
          'packages/donaco/lib/src/base/common/reg_exp.dart',
          'packages/donaco/test/base/test/common/reg_exp_test.dart',
        ),
        (
          'packages/donaco/lib/src/editor/browser/keys.dart',
          'packages/donaco/test/editor/test/browser/keys_test.dart',
        ),
      ],
    );
  });

  test('a file of fonaco has the test beside it, or all of its folder', () {
    const lib = 'packages/fonaco/lib/src/editor/browser';
    const tests = 'packages/fonaco/test/editor/browser';
    final units = ownUnits([], package: 'packages/fonaco/', [
      '$lib/viewport.dart',
      '$lib/parts/lines.dart',
      '$lib/parts/styles.dart',
      'packages/donaco/lib/src/base/common/data.dart',
      '$tests/viewport_test.dart',
      '$tests/parts/lines_test.dart',
      '$tests/parts/bars_test.dart',
      '$tests/parts/setup.dart',
    ]);
    expect(
      [for (final unit in units) (unit.dart, unit.testPaths.join(' '))],
      [
        ('$lib/parts/lines.dart', '$tests/parts/lines_test.dart'),
        (
          '$lib/parts/styles.dart',
          '$tests/parts/lines_test.dart $tests/parts/bars_test.dart',
        ),
        ('$lib/viewport.dart', '$tests/viewport_test.dart'),
      ],
    );
    expect(units.map((unit) => unit.package).toSet(), {'fonaco'});
  });

  group('tests at another place', () {
    const lib = 'packages/donaco/lib/src/editor';
    const tests = 'packages/donaco/test/editor';
    const paths = [
      '$lib/browser/keys.dart',
      '$lib/common/layout.dart',
      '$lib/common/range.dart',
      '$tests/test/browser/keys_test.dart',
      '$tests/test/common/range_test.dart',
      '$tests/test/browser/provider_test.dart',
      '$tests/test/browser/provider.dart',
    ];
    final rows = [
      Unit(
        upstream: 'src/vs/editor/common/range.ts',
        package: 'donaco',
        status: UnitStatus.verified,
        dart: '$lib/common/range.dart',
        tests: '$tests/test/common/range_test.dart',
      ),
    ];
    const OtherTest provider = (
      test: '$tests/test/browser/provider_test.dart',
      dart: '$lib/common/layout.dart',
      reason: 'As upstream.',
    );

    test('are read with their reasons', () {
      const header = 'test\tdart\treason\n';
      expect(parseOtherTests('${header}a_test.dart\t\tOur own.\n'), [
        (test: 'a_test.dart', dart: '', reason: 'Our own.'),
      ]);
      expect(parseOtherTests(header), isEmpty);
      for (final text in ['', '${header}a_test.dart\t\t', '${header}a\tb']) {
        expect(() => parseOtherTests(text), throwsFormatException);
      }
    });

    test('belong to the file that their row names', () {
      expect(
        [
          for (final unit in unitsOfFiles(rows, paths, [provider]))
            (unit.dart, unit.testPaths.join(' ')),
        ],
        [
          ('$lib/common/range.dart', '$tests/test/common/range_test.dart'),
          ('$lib/browser/keys.dart', '$tests/test/browser/keys_test.dart'),
          ('$lib/common/layout.dart', provider.test),
        ],
      );
    });

    test('are named when nothing knows them', () {
      expect(checkTestPlaces(rows, paths, [provider]), isEmpty);
      expect(checkTestPlaces(rows, paths, []), [
        '${provider.test}: no fault is tried with this test. Name it in '
            'units.tsv or in other_tests.tsv',
      ]);
      expect(
        checkTestPlaces(
          rows,
          [...paths, '$tests/common/layout_test.dart'],
          [provider],
        ),
        [
          '$tests/common/layout_test.dart: no fault is tried with this test. '
              'Move it to $tests/test/common/layout_test.dart, or name it in '
              'units.tsv',
        ],
      );
    });

    test('are named also in a package without faults', () {
      const test = 'packages/other/test/a_test.dart';
      expect(checkTestPlaces(rows, [...paths, test], [provider]), [
        '$test: no fault is tried with this test. Its package is not one of '
            'kPackages in tools/lib/ledger.dart',
      ]);
      const known = (test: test, dart: '', reason: 'Our own.');
      expect(
        checkTestPlaces(rows, [...paths, test], [provider, known]),
        isEmpty,
      );
    });

    test('have rows only while they need them', () {
      OtherTest row(String test, [String dart = '']) =>
          (test: test, dart: dart, reason: 'Our own.');
      expect(
        checkTestPlaces(rows, paths, [
          provider,
          row('$tests/gone_test.dart'),
          row(provider.test, '$lib/common/gone.dart'),
          row('$tests/test/browser/keys_test.dart'),
        ]),
        [
          'other_tests.tsv: no file "$tests/gone_test.dart"',
          'other_tests.tsv: no file "$lib/common/gone.dart"',
          'other_tests.tsv: $tests/test/browser/keys_test.dart needs no row',
        ],
      );
    });
  });
}
