import 'package:test/test.dart';

import 'fixture_folders.dart';
import 'read_fixtures.dart'
    if (dart.library.js_interop) 'read_fixtures_web.dart';

// Our own.
void main() {
  late Map<String, Map<String, String>> fixtures;
  setUpAll(() async => fixtures = await readFixtures());

  test('the folders are those of upstream', () {
    expect(fixtures.keys, unorderedEquals(kFixtureFolders));
  });

  test('each folder has two texts and the results of both algorithms', () {
    for (final MapEntry(key: folder, value: files) in fixtures.entries) {
      expect(files.keys, containsOnce(startsWith('1.')), reason: folder);
      expect(files.keys, containsOnce(startsWith('2.')), reason: folder);
      for (final algorithm in ['legacy', 'advanced']) {
        expect(
          files['$algorithm.expected.diff.json'],
          startsWith('{'),
          reason: folder,
        );
      }
    }
  });
}
