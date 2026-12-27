import 'dart:async';

import 'support/no_reported_errors.dart'
    if (dart.library.io) '../../donaco/test/base/test/common/utils.dart';

/// Runs around all tests of this package: `flutter test` looks for this file.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  ensureNoErrorsAreReportedInTestSuite();
  await testMain();
}
