@TestOn('vm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/platform/ask_for_screen_reader_native.dart';

import '../support/test_bus.dart';

/// The calls that were made, and what they give.
class _Calls({
  final bool workspace = false,
  final int flagResult = 1,
  final int flag = 0,
  final int registryError = 0,
  final int registry = 0,
}) implements ISystemCalls {
  final List<Object> all = [];

  @override
  bool askWorkspace(String selector) {
    all.add(selector);
    return workspace;
  }

  @override
  int systemParametersInfo(
    int action,
    int parameter,
    Uint32List value,
    int change,
  ) {
    all.add((action, parameter, value.toList().toString(), change));
    value[0] = flag;
    return flagResult;
  }

  @override
  int regGetValue(
    int key,
    String path,
    String name,
    int flags,
    Uint32List value,
    Uint32List size,
  ) {
    all.add((key & 0xffffffff, path, name, flags, '$value $size'));
    value[0] = registry;
    return registryError;
  }
}

class _MissingCalls() implements ISystemCalls {
  @override
  Never noSuchMethod(Invocation invocation) => throw ArgumentError('No symbol');
}

void main() {
  Future<bool> ask(String system, [ISystemCalls? calls]) => askForScreenReader(
    system: system,
    calls: calls ?? _MissingCalls(),
    environment: const {},
  );

  test('macOS says whether VoiceOver runs', () async {
    final calls = _Calls(workspace: true);
    expect(await ask('macos', calls), isTrue);
    expect(calls.all, ['isVoiceOverEnabled']);
    expect(await ask('macos', _Calls()), isFalse);
  });

  test('Windows has a flag, and Narrator a value of its own', () async {
    final calls = _Calls();
    expect(await ask('windows', calls), isFalse);
    // SPI_GETSCREENREADER; HKEY_CURRENT_USER and RRF_RT_REG_DWORD
    expect(calls.all, [
      (70, 0, '[0]', 0),
      (
        0x80000001,
        r'Software\Microsoft\Narrator\NoRoam',
        'RunningState',
        0x10,
        '[0] [4]',
      ),
    ]);
    for (final (calls, expected) in [
      (_Calls(flag: 1), true),
      (_Calls(registry: 1), true),
      (_Calls(flag: 1, registry: 1), true),
      // Nothing that failed counts.
      (_Calls(flag: 1, flagResult: 0), false),
      (_Calls(registry: 1, registryError: 2), false),
      (_Calls(registryError: 2), false),
      (_Calls(flagResult: 0), false),
    ]) {
      expect(await ask('windows', calls), expected);
    }
  });

  test('on Linux the bus is asked for the service of at-spi2-core', () async {
    final bus = await TestBus.open();
    addTearDown(bus.close);
    bus.answer([kBusAccepts, kBusName, busFlag(1)]);
    // The clock of a widget test stands still, and a timer in it is an error.
    final timers = <Duration>[];
    final answer = await runZoned(
      () => askForScreenReader(system: 'linux', environment: bus.environment),
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          timers.add(duration);
          return parent.createTimer(zone, duration, callback);
        },
      ),
    );
    expect(answer, isTrue);
    expect(timers, isEmpty);
    final heard = String.fromCharCodes(bus.heard.takeBytes());
    for (final name in [
      'org.a11y.Bus',
      '/org/a11y/bus',
      'org.a11y.Status',
      'IsEnabled',
    ]) {
      expect(heard, contains('$name\x00'));
    }
  }, testOn: '!windows');

  test('without a bus Linux has none', () async {
    expect(await ask('linux'), isFalse);
  });

  test('a system without these calls has none', () async {
    expect(await ask('macos'), isFalse);
    expect(await ask('windows'), isFalse);
    expect(await ask('fuchsia'), isFalse);
  });

  test('the calls of this system can be made', () async {
    // Nobody listens to the tests, and they have no window.
    expect(await askForScreenReader(environment: const {}), isFalse);
  }, testOn: 'mac-os');
}
