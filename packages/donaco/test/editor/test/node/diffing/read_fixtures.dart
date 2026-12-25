import 'dart:io';

/// The files of upstream's `fixtures`, by their folder and their name.
///
/// They are read from `upstream/`, and are not copied into this repository.
/// `tools/fetch_upstream.dart` gets them. Without them this throws: a test that
/// is left out would look as if it had passed.
Future<Map<String, Map<String, String>>> readFixtures() async {
  const path = 'upstream/src/vs/editor/test/node/diffing/fixtures';
  // `dart test` runs in the package, `tools/mutate.dart` in the root.
  var root = Directory.current;
  while (!Directory('${root.path}/$path').existsSync()) {
    if (root.path == root.parent.path) {
      throw StateError(
        'There is no $path. Run `dart run tools/fetch_upstream.dart` in the '
        'root of the repository.',
      );
    }
    root = root.parent;
  }

  final fixtures = <String, Map<String, String>>{};
  final folders = Directory('${root.path}/$path').listSync();
  for (final folder in folders.whereType<Directory>()) {
    fixtures[_nameOf(folder)] = {
      for (final file in folder.listSync().whereType<File>())
        _nameOf(file): file.readAsStringSync(),
    };
  }
  return fixtures;
}

String _nameOf(FileSystemEntity entity) =>
    entity.uri.pathSegments.lastWhere((segment) => segment.isNotEmpty);
