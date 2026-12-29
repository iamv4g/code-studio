import 'package:test/test.dart';

/// Does the same as `read_cases.dart` in a browser, but only while a test or its
/// `setUpAll` runs.
Future<String> readCases() async =>
    (await spawnHybridUri('read_cases_hybrid.dart').stream.first)! as String;
