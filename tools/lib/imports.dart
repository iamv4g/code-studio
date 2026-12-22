/// Reads which upstream files an upstream file needs.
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
