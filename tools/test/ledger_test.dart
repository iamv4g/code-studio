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
}
