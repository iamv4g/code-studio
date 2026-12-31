import 'dart:async';

import 'package:donaco/donaco.dart' as donaco;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/fonaco.dart';

void main() {
  final setTimeout0 = donaco.setTimeout0;

  tearDown(() {
    donaco.setTimeout0 = setTimeout0;
    debugDefaultTargetPlatformOverride = null;
    donaco.operatingSystem = .linux;
    ImmediateFrames.isEnabled = false;
  });

  test('the editor follows the conventions of the system', () {
    expect(
      {
        for (final platform in TargetPlatform.values)
          platform: operatingSystemOf(platform),
      },
      {
        TargetPlatform.android: donaco.OperatingSystem.linux,
        TargetPlatform.fuchsia: donaco.OperatingSystem.linux,
        TargetPlatform.iOS: donaco.OperatingSystem.macintosh,
        TargetPlatform.linux: donaco.OperatingSystem.linux,
        TargetPlatform.macOS: donaco.OperatingSystem.macintosh,
        TargetPlatform.windows: donaco.OperatingSystem.windows,
      },
    );
  });

  test('initializePlatform tells donaco the system', () {
    debugDefaultTargetPlatformOverride = .windows;
    initializePlatform();
    expect(donaco.operatingSystem, donaco.OperatingSystem.windows);
    debugDefaultTargetPlatformOverride = .macOS;
    initializePlatform();
    expect(donaco.operatingSystem, donaco.OperatingSystem.macintosh);
  });

  test('initializePlatform draws typed text at once unless told otherwise', () {
    expect(ImmediateFrames.isEnabled, isFalse);
    initializePlatform();
    expect(ImmediateFrames.isEnabled, isTrue);
    ImmediateFrames.isEnabled = false;
    expect(ImmediateFrames.isEnabled, isFalse);
  });

  test('setTimeout0 calls later, in order, and not after a dispose', () async {
    initializePlatform();
    final calls = <int>[];
    final done = Completer<void>();
    donaco.setTimeout0(() => calls.add(1));
    donaco.setTimeout0(() => calls.add(2)).dispose();
    donaco.setTimeout0(() {
      calls.add(3);
      donaco.setTimeout0(() {
        calls.add(4);
        done.complete();
      });
    });
    expect(calls, isEmpty);
    await done.future;
    expect(calls, [1, 3, 4]);
  });

  test('setTimeout0 calls in the zone of the caller', () async {
    initializePlatform();
    // The first call may open what all others use, so it is made elsewhere.
    donaco.setTimeout0(() {});
    final seen = Completer<Object?>();
    runZoned(
      () => donaco.setTimeout0(() => seen.complete(Zone.current[#name])),
      zoneValues: {#name: 'inner'},
    );
    expect(await seen.future, 'inner');
  });

  test('an error in setTimeout0 goes to the zone of the caller', () async {
    initializePlatform();
    donaco.setTimeout0(() {});
    final caught = Completer<Object>();
    runZonedGuarded(
      () => donaco.setTimeout0(() => throw const FormatException('test')),
      (error, _) => caught.complete(error),
    );
    expect(
      await caught.future.timeout(const Duration(seconds: 5)),
      isFormatException,
    );
    // The calls after it still come.
    final next = Completer<void>();
    donaco.setTimeout0(next.complete);
    await next.future;
  });

  test('a chain of setTimeout0 does not wait in a browser', () async {
    initializePlatform();
    const count = 200;
    final done = Completer<void>();
    var left = count;
    void next() {
      if (--left == 0) {
        done.complete();
      } else {
        donaco.setTimeout0(next);
      }
    }

    final watch = Stopwatch()..start();
    donaco.setTimeout0(next);
    await done.future;
    // Nested timers of a browser take at least 4 ms each, 800 in total.
    expect(watch.elapsedMilliseconds, lessThan(400));
  }, skip: !kIsWeb);
}
