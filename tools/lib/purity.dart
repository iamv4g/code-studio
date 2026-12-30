/// Keeps `donaco`, `dextmate` and `avide_textmate` free of platform libraries, and
/// the regular expressions of `dextmate` free of everything else.
library;

const _allowedSdkLibraries = {
  'dart:async',
  'dart:collection',
  'dart:convert',
  'dart:math',
  'dart:typed_data',
};

/// The packages that each package may use.
const _allowedPackages = {
  'donaco': {'donaco', 'collection', 'meta'},
  'dextmate': {'dextmate', 'meta'},
  // It joins the other two, which know nothing of it.
  'avide_textmate': {'avide_textmate', 'dextmate', 'donaco', 'meta'},
};

/// The packages that [findForbiddenImports] knows.
Iterable<String> get kPurePackages => _allowedPackages.keys;

final _directive = RegExp(
  r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]([^;]*);''',
  multiLine: true,
);
final _conditionalUri = RegExp(r'''\bif\s*\([^)]*\)\s*['"]([^'"]+)['"]''');

/// Returns the URIs [source] imports or exports that [package] may not use.
List<String> findForbiddenImports(String source, {String package = 'donaco'}) =>
    [
      for (final uri in _importsOf(source))
        if (!_isAllowed(uri, package)) uri,
    ];

/// Returns the URIs [source] imports or exports from outside its directory.
///
/// For `packages/dextmate/lib/src/regex`, which knows nothing of grammars and
/// of the editor, so that something else can use it.
List<String> findImportsFromOutside(String source) => [
  for (final uri in _importsOf(source))
    if (uri.contains('/') && !uri.startsWith('package:meta/')) uri,
];

Iterable<String> _importsOf(String source) => [
  for (final match in _directive.allMatches(source))
    for (final uri in [
      match[1]!,
      ..._conditionalUri.allMatches(match[2]!).map((m) => m[1]!),
    ])
      uri,
];

bool _isAllowed(String uri, String package) {
  if (uri.startsWith('dart:')) return _allowedSdkLibraries.contains(uri);
  if (uri.startsWith('package:')) {
    final used = uri.substring('package:'.length).split('/').first;
    return _allowedPackages[package]!.contains(used);
  }
  return true;
}
