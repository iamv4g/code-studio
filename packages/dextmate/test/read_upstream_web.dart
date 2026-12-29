import 'package:test/test.dart';

/// Does the same as `read_upstream.dart` in a browser, but only while a test or its
/// `setUpAll` runs.
Future<Map<String, String>> readUpstream(List<String> paths) async {
  final files = await spawnHybridUri(
    '/test/read_upstream_hybrid.dart',
    message: paths,
  ).stream.first;
  return (files! as Map<Object?, Object?>).cast();
}
