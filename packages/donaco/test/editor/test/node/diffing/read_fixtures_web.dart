import 'package:test/test.dart';

/// Does the same as `read_fixtures.dart` in a browser, but only while a test or
/// its `setUpAll` runs.
Future<Map<String, Map<String, String>>> readFixtures() async {
  final fixtures = await spawnHybridUri('read_fixtures_hybrid.dart')
      .stream
      .first;
  return {
    for (final MapEntry(key: folder, value: files)
        in (fixtures! as Map<Object?, Object?>).entries)
      folder! as String: (files! as Map<Object?, Object?>).cast(),
  };
}
