import 'package:code_studio_tools/test_systems.dart';
import 'package:test/test.dart';

void main() {
  const path = 'packages/fonaco/test/platform/a_test.dart';

  test('a test may not name a system to Flutter alone', () {
    expect(
      checkTestSystems(path, '''
variant: TargetPlatformVariant.only(.macOS)
variant: const TargetPlatformVariant({.macOS})
debugDefaultTargetPlatformOverride = .macOS;
'''),
      [
        startsWith('TargetPlatformVariant names'),
        startsWith('debugDefaultTargetPlatformOverride names'),
      ],
    );
  });

  test('a test may name it to both, and read it', () {
    expect(
      checkTestSystems(path, '''
variant: SystemVariant.only(.macOS)
testSystem = .macOS;
if (defaultTargetPlatform == .macOS) {}
'''),
      isEmpty,
    );
  });

  test('what names it to both may use what Flutter has', () {
    expect(
      checkTestSystems(
        'packages/fonaco/test/support/test_system.dart',
        'debugDefaultTargetPlatformOverride = system;',
      ),
      isEmpty,
    );
  });
}
