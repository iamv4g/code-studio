import 'dart:io';

/// The files [paths] of `upstream_packages/`, with their contents.
///
/// They are not copied into this repository; `tools/fetch_upstream.dart` gets
/// them. Without one of them this throws: a test that is left out would look as if
/// it had passed.
Future<Map<String, String>> readUpstream(List<String> paths) async {
  // `dart test` runs in the package, `tools/mutate.dart` in the root.
  var root = Directory.current;
  while (!File('${root.path}/upstream_packages/${paths.first}').existsSync()) {
    if (root.path == root.parent.path) {
      throw StateError(
        'There is no upstream_packages/${paths.first}. Run '
        '`dart run tools/fetch_upstream.dart` in the root of the repository.',
      );
    }
    root = root.parent;
  }
  return {
    for (final path in paths)
      path: File('${root.path}/upstream_packages/$path').readAsStringSync(),
  };
}
