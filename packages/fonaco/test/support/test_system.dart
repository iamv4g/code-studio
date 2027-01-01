import 'package:donaco/donaco.dart' show operatingSystem;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/fonaco.dart' show operatingSystemOf;

/// The system that a test runs as, for Flutter and for `donaco`. With null it is
/// again that of a test that names none.
///
/// Flutter alone would leave `donaco` with the keys of Linux, and a test for macOS
/// would pass without having tried those of macOS. `tools/check_port.dart` therefore
/// allows no other way to set it.
set testSystem(TargetPlatform? system) {
  debugDefaultTargetPlatformOverride = system;
  operatingSystem = system == null ? .linux : operatingSystemOf(system);
}

/// Runs a test once as each of these systems, see [testSystem].
class SystemVariant extends TargetPlatformVariant {
  const new(super.values);
  new only(super.platform) : super.only();
  new desktop() : super.desktop();
  new all({super.excluding}) : super.all();

  @override
  Future<TargetPlatform?> setUp(TargetPlatform value) async {
    testSystem = value;
    return null;
  }

  @override
  Future<void> tearDown(TargetPlatform value, TargetPlatform? memento) async =>
      testSystem = null;
}
