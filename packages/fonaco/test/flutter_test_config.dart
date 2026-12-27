import 'dart:async';

import '../../donaco/test/base/test/common/utils.dart';

/// Runs around all tests of this package: `flutter test` looks for this file.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  ensureNoErrorsAreReportedInTestSuite();
  await testMain();
}
