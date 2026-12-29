import 'dart:io';

/// The file of Oniguruma with the cases for UTF-8.
///
/// It is read from `upstream_packages/`, and is not copied into this repository.
/// `tools/fetch_upstream.dart` gets it. Without it this throws: a test that is
/// left out would look as if it had passed.
Future<String> readCases() async {
  const path = 'upstream_packages/oniguruma/test/test_utf8.c';
  // `dart test` runs in the package, `tools/mutate.dart` in the root.
  var root = Directory.current;
  while (!File('${root.path}/$path').existsSync()) {
    if (root.path == root.parent.path) {
      throw StateError(
        'There is no $path. Run `dart run tools/fetch_upstream.dart` in the '
        'root of the repository.',
      );
    }
    root = root.parent;
  }
  return File('${root.path}/$path').readAsStringSync();
}
