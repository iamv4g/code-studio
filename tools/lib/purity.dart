/// Keeps `donaco` free of platform libraries.
library;

const _allowedSdkLibraries = {
  'dart:async',
  'dart:collection',
  'dart:convert',
  'dart:math',
  'dart:typed_data',
};

const _allowedPackages = {'donaco', 'collection', 'meta'};

final _directive = RegExp(
  r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]([^;]*);''',
  multiLine: true,
);
final _conditionalUri = RegExp(r'''\bif\s*\([^)]*\)\s*['"]([^'"]+)['"]''');

/// Returns the URIs [source] imports or exports that `donaco` may not use.
List<String> findForbiddenImports(String source) => [
  for (final match in _directive.allMatches(source))
    for (final uri in [
      match[1]!,
      ..._conditionalUri.allMatches(match[2]!).map((m) => m[1]!),
    ])
      if (!_isAllowed(uri)) uri,
];

bool _isAllowed(String uri) {
  if (uri.startsWith('dart:')) return _allowedSdkLibraries.contains(uri);
  if (uri.startsWith('package:')) {
    final package = uri.substring('package:'.length).split('/').first;
    return _allowedPackages.contains(package);
  }
  return true;
}
