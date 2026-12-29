import 'package:code_studio_tools/ledger.dart';
import 'package:code_studio_tools/repository.dart';
import 'package:test/test.dart';

void main() {
  const upstream = 'src/vs/editor/test/a.test.ts';
  const first = 'packages/donaco/test/a_test.dart';
  const second = 'packages/fonaco/test/a_test.dart';

  /// Matches the names [upstreamNames] with two files that both port [upstream].
  ({Set<String> complete, int matched, List<String> problems}) match(
    List<String> upstreamNames, {
    required List<String> inFirst,
    required List<String> inSecond,
    List<String> excused = const [],
  }) {
    String sourceOf(String function, List<String> names) => [
      '// Upstream: $upstream',
      for (final name in names) "  $function('$name', () {});",
    ].join('\n');
    final problems = <String>[];
    final (:complete, split: _, :matched) = matchPortedTests(
      {
        first: sourceOf('test', inFirst),
        second: sourceOf('testWidgets', inSecond),
      },
      {upstream: upstreamNames},
      {upstream: excused},
      problems,
    );
    return (
      complete: complete,
      matched: matched[upstream]!,
      problems: problems,
    );
  }

  test('a name in one of two files is found', () {
    final result = match(['a', 'b'], inFirst: ['a'], inSecond: ['b']);
    expect(result.problems, isEmpty);
    expect(result.matched, 2);
    expect(result.complete, {first, second});
  });

  test('a name in neither file is reported once, with both paths', () {
    final result = match(['a', 'b', 'c'], inFirst: ['a'], inSecond: ['b']);
    expect(result.problems, ['$first, $second: missing upstream test "c"']);
    expect(result.matched, 2);
    expect(result.complete, isEmpty);
  });

  test('a name that upstream has twice is needed twice', () {
    List<String> problems(List<String> inFirst, List<String> inSecond) =>
        match(['a', 'a'], inFirst: inFirst, inSecond: inSecond).problems;
    expect(problems(['a'], []), ['$first, $second: missing upstream test "a"']);
    expect(problems(['a'], ['a']), isEmpty);
    expect(problems(['a', 'a'], []), isEmpty);
  });

  test('an excused name is neither missing nor ported', () {
    final result = match(
      ['a', 'b'],
      inFirst: ['a'],
      inSecond: [],
      excused: ['b'],
    );
    expect(result.problems, isEmpty);
    expect(result.matched, 1);
  });

  test(
    'a file without upstream misses nothing, one with a wrong name does',
    () {
      final problems = <String>[];
      final result = matchPortedTests(
        {first: 'void main() {}', second: '// Upstream: src/vs/b.test.ts\n'},
        {},
        {},
        problems,
      );
      expect(result.complete, {first});
      expect(problems, ['$second: unknown upstream test src/vs/b.test.ts']);
    },
  );

  test('only an upstream file with several Dart files is split', () {
    final result = matchPortedTests(
      {
        first: '// Upstream: $upstream\n',
        second: '// Upstream: $upstream\n',
        'packages/donaco/test/b_test.dart': '// Upstream: src/vs/b.test.ts\n',
      },
      {upstream: [], 'src/vs/b.test.ts': []},
      {},
      [],
    );
    expect(result.split, {
      upstream: [first, second],
    });
  });

  test('one unit has to name all files of an upstream file', () {
    List<String> check(List<String> rows) => checkSplitTests(
      [
        for (final tests in rows)
          Unit(
            upstream: 'src/vs/editor/a.ts',
            package: 'donaco',
            status: UnitStatus.verified,
            tests: tests,
          ),
      ],
      {
        upstream: [first, second],
      },
    );
    final problems = [
      '$upstream: no unit names all of its files: $first, $second',
    ];
    expect(check([first]), problems);
    expect(check([first, second]), problems);
    expect(check([first, '$second;$first;c_test.dart']), isEmpty);
  });
}
