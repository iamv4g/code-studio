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
  return 'donaco';
}

/// Whether [path] is a source file the ledger tracks.
bool isTrackedSource(String path) =>
    path.startsWith('src/vs/editor/') &&
    path.endsWith('.ts') &&
    !path.endsWith('.d.ts') &&
    !path.contains('/test/');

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

/// Upstream puts `test/` before `common/` and `browser/`: `base/common/uri.ts`
/// is tested in `base/test/common/uri.test.ts`.
String _testOf(String source) => source
    .replaceFirstMapped(
      RegExp('/(?:common|browser)/'),
      (match) => '/test${match[0]}',
    )
    .replaceFirst(RegExp(r'\.dart$'), '_test.dart');
