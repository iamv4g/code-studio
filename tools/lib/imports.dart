/// Reads which files a file needs, upstream and here.
library;

final _from = RegExp(
  r'''^\s*(?:import|export)\b[^;'"]*?(?:from\s*)?['"](\.[^'"]+)['"]''',
  multiLine: true,
);

/// Returns the repository paths of the relative imports of [source], sorted.
List<String> readImports(String path, String source) {
  final result = <String>{};
  for (final match in _from.allMatches(source)) {
    final target = Uri.parse(path).resolve(match[1]!).path;
    if (target.endsWith('.js')) {
      result.add('${target.substring(0, target.length - 3)}.ts');
    }
  }
  return result.toList()..sort();
}

/// The [tests] that import the file [dart] of a package themselves and are not
/// [known], sorted. The keys are paths, the values the sources.
///
/// Many tests need a file only to make something with it, so that this is a hint
/// and no fault.
List<String> testsBeside(
  String dart,
  Map<String, String> tests, {
  required Iterable<String> known,
}) {
  final [_, package, _, ...path] = dart.split('/');
  final import = "import 'package:$package/${path.join('/')}'";
  return [
    for (final MapEntry(key: test, value: source) in tests.entries)
      if (source.contains(import) && !known.contains(test)) test,
  ]..sort();
}
