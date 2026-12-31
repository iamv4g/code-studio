/// Keeps the tests of `fonaco` from naming a system to Flutter alone.
library;

/// The only files that may: what names it to `donaco` too, and the test of
/// `initializePlatform`.
const _kAllowed = {
  'packages/fonaco/test/support/test_system.dart',
  'packages/fonaco/test/platform/platform_test.dart',
};

final _ofFlutter = RegExp(
  r'\b(?:TargetPlatformVariant|debugDefaultTargetPlatformOverride)\b',
);

/// Finds in the [source] of a test at [path] what names a system to Flutter and
/// leaves `donaco` with the one before: the test would try other keys than its name
/// says.
List<String> checkTestSystems(String path, String source) => [
  if (!_kAllowed.contains(path))
    for (final name in {
      for (final match in _ofFlutter.allMatches(source)) match[0]!,
    })
      '$name names the system to Flutter alone, use support/test_system.dart',
];
