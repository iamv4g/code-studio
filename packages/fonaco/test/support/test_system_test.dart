import 'package:donaco/donaco.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_system.dart';

void main() {
  tearDown(() {
    expect(defaultTargetPlatform, TargetPlatform.android);
    expect(operatingSystem, OperatingSystem.linux);
  });

  testWidgets('a variant names the system to Flutter and to donaco', (_) async {
    expect(operatingSystem, switch (defaultTargetPlatform) {
      .macOS || .iOS => OperatingSystem.macintosh,
      .windows => OperatingSystem.windows,
      _ => OperatingSystem.linux,
    });
  }, variant: SystemVariant.all());

  test('a test can change its system', () {
    testSystem = .macOS;
    expect(defaultTargetPlatform, TargetPlatform.macOS);
    expect(operatingSystem, OperatingSystem.macintosh);
    testSystem = null;
  });
}
