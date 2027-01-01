import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'support/no_reported_errors.dart'
    if (dart.library.io) '../../donaco/test/base/test/common/utils.dart';
import 'support/test_system.dart';

/// Runs around all tests of this package: `flutter test` looks for this file.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  ensureNoErrorsAreReportedInTestSuite();
  // Also after a test that failed before it did so itself.
  tearDown(() => testSystem = null);
  await testMain();
}
