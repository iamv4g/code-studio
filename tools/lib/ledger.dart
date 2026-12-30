/// The port ledger: one row per upstream source file.
library;

/// How far the port of an upstream file is.
enum UnitStatus { todo, partial, verified, skip }

/// One row of `port/ledger/units.tsv`.
class Unit {
  Unit({
    required this.upstream,
    required this.package,
    required this.status,
    this.lines = 0,
    this.dart = '',
    this.tests = '',
    this.note = '',
  });

  /// Path of the upstream file, from the root of the VS Code repository.
  final String upstream;

  /// The package that owns the port, or `tbd` while that is undecided.
  final String package;
  final UnitStatus status;

  /// Length of the upstream file, to weigh the progress.
  final int lines;

  /// Path of the Dart file, from the root of this repository.
  final String dart;

  /// Dart test files that prove the unit, separated by `;`.
  final String tests;

  /// Why the unit is skipped, or what is still open.
  final String note;

  Unit withLines(int lines) => Unit(
    upstream: upstream,
    package: package,
    status: status,
    lines: lines,
    dart: dart,
    tests: tests,
    note: note,
  );

  Unit withTests(Iterable<String> paths) => Unit(
    upstream: upstream,
    package: package,
    status: status,
    lines: lines,
    dart: dart,
    tests: paths.join(';'),
    note: note,
  );

  List<String> get testPaths =>
      tests.split(';').where((path) => path.isNotEmpty).toList();

  /// The files that this row names and [exists] does not find, whatever its
  /// status: a wrong separator between two tests shows here too.
  List<String> missingFiles(bool Function(String path) exists) => [
    for (final path in [if (dart.isNotEmpty) dart, ...testPaths])
      if (!exists(path)) path,
  ];
}

const _header = 'upstream\tpackage\tstatus\tlines\tdart\ttests\tnote';

String formatUnits(Iterable<Unit> units) {
  final sorted = units.toList()
    ..sort((a, b) => a.upstream.compareTo(b.upstream));
  return [
    _header,
    for (final unit in sorted)
      [
        unit.upstream,
        unit.package,
        unit.status.name,
        unit.lines,
        unit.dart,
        unit.tests,
        unit.note,
      ].join('\t'),
    '',
  ].join('\n');
}

List<Unit> parseUnits(String content) {
  final lines = content.split('\n').where((line) => line.isNotEmpty).toList();
  if (lines.isEmpty || lines.first != _header) {
    throw const FormatException('units.tsv has an unexpected header');
  }
  return [for (final line in lines.skip(1)) _parseUnit(line)];
}

Unit _parseUnit(String line) {
  final cells = line.split('\t');
  if (cells.length != 7) {
    throw FormatException('Expected 7 cells, found ${cells.length}', line);
  }
  return Unit(
    upstream: cells[0],
    package: cells[1],
    status: UnitStatus.values.byName(cells[2]),
    lines: int.parse(cells[3]),
    dart: cells[4],
    tests: cells[5],
    note: cells[6],
  );
}

/// The initial row for a source file of `src/vs/editor`.
Unit defaultUnit(String upstream) {
  const skipped = {
    'src/vs/editor/contrib/inlineCompletions/': 'AI features are out of scope',
    'src/vs/editor/contrib/gpu/': 'WebGPU rendering; the views draw natively',
    'src/vs/editor/browser/gpu/': 'WebGPU rendering; the views draw natively',
    'src/vs/editor/standalone/': 'Embedding API of the web build',
  };
  for (final MapEntry(key: prefix, value: reason) in skipped.entries) {
    if (upstream.startsWith(prefix)) {
      return Unit(
        upstream: upstream,
        package: '-',
        status: UnitStatus.skip,
        note: reason,
      );
    }
  }
  return Unit(
    upstream: upstream,
    package: _defaultPackage(upstream),
    status: UnitStatus.todo,
  );
}

String _defaultPackage(String upstream) {
  // Upstream keeps view code and platform-independent logic of a contribution
  // side by side in `browser/`, so each file needs a decision of its own.
  if (upstream.startsWith('src/vs/editor/contrib/')) return 'tbd';
  if (upstream.startsWith('src/vs/editor/browser/')) return 'fonaco';
  if (!isOfVsCode(upstream)) return 'dextmate';
  return 'donaco';
}

/// Whether [path] is a source file the ledger tracks, of the editor or of a
/// package that VS Code uses.
bool isTrackedSource(String path) =>
    (path.startsWith('src/vs/editor/') ||
        path.startsWith(kUpstreamPackages) && path.contains('/src/')) &&
    path.endsWith('.ts') &&
    !path.endsWith('.d.ts') &&
    !path.contains(RegExp('/tests?/'));

/// Names the test files among [upstreamTests] of a package that no Dart test
/// declares, although each row of the package is finished.
///
/// The rows of a package are few, and its tests are not beside its sources. The
/// ported tests alone would not say that a file is missing.
List<String> checkPackageTests(
  List<Unit> units,
  Iterable<String> upstreamTests,
  Set<String> declared,
) {
  String packageOf(String path) => path.split('/').take(2).join('/');
  final unfinished = {
    for (final unit in units)
      if (unit.status case .todo || .partial) packageOf(unit.upstream),
  };
  return [
    for (final test in upstreamTests)
      if (!isOfVsCode(test) &&
          !unfinished.contains(packageOf(test)) &&
          !declared.contains(test))
        '$test: no Dart test has the comment "// Upstream: $test", but each row '
            'of the package is finished',
  ];
}

/// The folder with the sources of packages that VS Code uses. Their paths in the
/// ledger begin with it, those of VS Code with `src/`.
const kUpstreamPackages = 'upstream_packages/';

/// Whether [path] of the ledger is of VS Code and not of one of its packages.
bool isOfVsCode(String path) => !path.startsWith(kUpstreamPackages);

/// Where the upstream file [path] of the ledger is, from the root of this
/// repository.
String upstreamFileOf(String path) =>
    isOfVsCode(path) ? 'upstream/$path' : path;

/// Where upstream keeps the tests of the source file [path] outside of
/// `src/vs/editor`, or null for a file of the editor, whose tests are all
/// tracked anyway.
String? siblingTestOf(String path) {
  final match = RegExp(r'^(src/vs/(?:base|platform/[^/]+)/)([^/]+/.*)\.ts$')
      .firstMatch(path);
  return match == null ? null : '${match[1]}test/${match[2]}.test.ts';
}

/// The upstream test file a Dart test declares with an `Upstream:` comment.
String? upstreamTestOf(String dartSource) => RegExp(
  r'^// Upstream: (\S+\.test\.ts)$',
  multiLine: true,
).firstMatch(dartSource)?[1];

/// A row of `excused_tests.tsv`: an upstream test that has no port.
class const ExcusedTest({
  /// The upstream test file.
  required final String file,
  required final String name,
  required final String reason,

  /// The upstream source file with whose port the test comes, or null if it can
  /// never apply here.
  final String? waitsFor,
});

/// Reads `excused_tests.tsv`. What is wrong with a row goes to [problems], also
/// that it waits for a file whose port is complete.
List<ExcusedTest> parseExcusedTests(
  String content,
  List<Unit> units,
  List<String> problems,
) {
  final status = {for (final unit in units) unit.upstream: unit.status};
  final result = <ExcusedTest>[];
  for (final line in content.split('\n').skip(1)) {
    if (line.isEmpty) continue;
    final cells = line.split('\t');
    if (cells.length < 3 ||
        cells.length > 4 ||
        cells.any((cell) => cell.trim().isEmpty)) {
      problems.add(
        'excused_tests.tsv: expected file, name, reason and perhaps the file '
        'that it waits for: $line',
      );
      continue;
    }
    final test = ExcusedTest(
      file: cells[0],
      name: cells[1],
      reason: cells[2],
      waitsFor: cells.elementAtOrNull(3),
    );
    result.add(test);
    if (test.waitsFor case final file?) {
      final problem = switch (status[file]) {
        .todo || .partial => null,
        .verified => 'is verified: port the test',
        .skip => 'is never ported',
        null => 'has no row in units.tsv',
      };
      if (problem != null) {
        problems.add(
          'excused_tests.tsv: "${test.name}" waits for $file, which $problem',
        );
      }
    }
  }
  return result;
}

/// Names of [upstream] that [dart] neither declares nor excuses.
///
/// A name upstream declares twice must be declared twice.
List<String> missingTests(
  List<String> upstream,
  List<String> dart,
  Iterable<String> excused,
) {
  final available = <String, int>{};
  for (final name in dart.followedBy(excused)) {
    available.update(name, (count) => count + 1, ifAbsent: () => 1);
  }
  final missing = <String>[];
  for (final name in upstream) {
    final count = available[name] ?? 0;
    if (count == 0) {
      missing.add(name);
    } else {
      available[name] = count - 1;
    }
  }
  return missing;
}

/// Returns one unit for each Dart file of [units], with the tests of all of them.
///
/// Some files hold the port of more than one upstream file. Each of those has a
/// row in the ledger, but whoever works on the Dart files must see them once.
List<Unit> oncePerFile(List<Unit> units) {
  final files = <String, Unit>{};
  for (final unit in units) {
    files.update(
      unit.dart,
      (first) => first.withTests({...first.testPaths, ...unit.testPaths}),
      ifAbsent: () => unit,
    );
  }
  return [...files.values];
}

/// Returns a unit for each source file among [paths] of [package] that no unit
/// of [ported] names, with the test at the same place if there is one.
///
/// These are files that upstream does not have. They have no row in the ledger,
/// but must be tested as well. No scenario reaches a file of `fonaco`, so that
/// one without such a test gets all tests of its folder.
List<Unit> ownUnits(
  List<Unit> ported,
  List<String> paths, {
  String package = 'packages/donaco/',
}) {
  final sources = '${package}lib/src/';
  final tests = '${package}test/';
  final known = {for (final unit in ported) unit.dart};
  final existing = paths.toSet();
  return [
    for (final path in paths.toList()..sort())
      if (path.startsWith(sources) &&
          path.endsWith('.dart') &&
          !known.contains(path))
        Unit(
          upstream: '',
          package: package.split('/')[1],
          status: UnitStatus.partial,
          dart: path,
          tests: switch (path.substring(sources.length)) {
            final source when existing.contains('$tests${_testOf(source)}') =>
              '$tests${_testOf(source)}',
            final source when package == 'packages/fonaco/' => _ownTestsOf(
              '$tests$source',
              existing,
            ).join(';'),
            _ => '',
          },
        ),
  ];
}

/// The test of our own for a source file whose place among the tests is [path],
/// or if there is none all tests beside it.
Iterable<String> _ownTestsOf(String path, Set<String> existing) {
  final test = path.replaceFirst(RegExp(r'\.dart$'), '_test.dart');
  if (existing.contains(test)) return [test];
  final folder = path.substring(0, path.lastIndexOf('/') + 1);
  return existing.where(
    (path) => path.startsWith(folder) && path.endsWith('_test.dart'),
  );
}

/// The packages whose files the ledger knows.
const kPackages = [
  'packages/donaco/',
  'packages/fonaco/',
  'packages/dextmate/',
  'packages/avide_textmate/',
];

/// A row of `other_tests.tsv`: a test file that no row of `units.tsv` names and
/// that does not stand where [ownUnits] looks for it.
typedef OtherTest = ({String test, String dart, String reason});

const _otherTestsHeader = 'test\tdart\treason';

/// Reads `other_tests.tsv`. A row without the file that it tests stands for a
/// test of no single file.
List<OtherTest> parseOtherTests(String text) {
  final [header, ...lines] = text.trimRight().split('\n');
  if (header != _otherTestsHeader) {
    throw FormatException('Expected "$_otherTestsHeader"', header);
  }
  return [
    for (final line in lines)
      if (line.split('\t') case [final test, final dart, final reason]
          when reason.isNotEmpty)
        (test: test, dart: dart, reason: reason)
      else
        throw FormatException('Expected a test, its file and a reason', line),
  ];
}

/// Every source file of the packages with all tests that must notice a fault in
/// it: those of its rows, or that of [ownUnits], and those of [others].
///
/// [paths] are the files of the packages.
List<Unit> unitsOfFiles(
  List<Unit> rows,
  List<String> paths,
  List<OtherTest> others,
) {
  final ported = oncePerFile([
    for (final unit in rows)
      if (kPackages.any(unit.dart.startsWith)) unit,
  ]);
  return [
    for (final unit in [
      ...ported,
      for (final package in kPackages)
        ...ownUnits(ported, [
          for (final path in paths)
            if (path.startsWith(package)) path,
        ], package: package),
    ])
      unit.withTests({
        ...unit.testPaths,
        for (final other in others)
          if (other.dart == unit.dart) other.test,
      }),
  ];
}

/// Names each test file among [paths] with which no fault would be tried, and
/// each row of [others] that is wrong.
///
/// `dart test` runs such a file as every other, so that nothing else shows it.
List<String> checkTestPlaces(
  List<Unit> rows,
  List<String> paths,
  List<OtherTest> others,
) {
  final existing = paths.toSet();
  final known = {
    for (final unit in unitsOfFiles(rows, paths, const [])) ...unit.testPaths,
  };
  final listed = {for (final other in others) other.test};
  return [
    for (final (:test, :dart, reason: _) in others)
      if (!existing.contains(test))
        'other_tests.tsv: no file "$test"'
      else if (dart.isNotEmpty && !existing.contains(dart))
        'other_tests.tsv: no file "$dart"'
      else if (known.contains(test))
        'other_tests.tsv: $test needs no row',
    for (final path in paths.toList()..sort())
      if (path.endsWith('_test.dart') &&
          !known.contains(path) &&
          !listed.contains(path))
        '$path: no fault is tried with this test. ${_adviceFor(path, paths)}',
  ];
}

/// Where the test at [path] should stand, if it has the name of a source file.
String _adviceFor(String path, List<String> paths) {
  final package = kPackages.where(path.startsWith).firstOrNull;
  if (package == null) {
    return 'Its package is not one of kPackages in tools/lib/ledger.dart';
  }
  final sources = '${package}lib/src/';
  final name = path.split('/').last.replaceFirst('_test.dart', '.dart');
  final places = [
    for (final source in paths)
      if (source.startsWith(sources) && source.endsWith('/$name'))
        '${package}test/${_testOf(source.substring(sources.length))}',
  ];
  return places.isEmpty
      ? 'Name it in units.tsv or in other_tests.tsv'
      : 'Move it to ${places.join(' or ')}, or name it in units.tsv';
}

/// Upstream puts `test/` before `common/` and `browser/`: `base/common/uri.ts`
/// is tested in `base/test/common/uri.test.ts`.
String _testOf(String source) => source
    .replaceFirstMapped(
      RegExp('/(?:common|browser)/'),
      (match) => '/test${match[0]}',
    )
    .replaceFirst(RegExp(r'\.dart$'), '_test.dart');
