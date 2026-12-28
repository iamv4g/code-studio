@TestOn('vm')
@OnPlatform({'windows': Skip('There is no such bus.')})
@Timeout(Duration(seconds: 10))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/platform/session_bus.dart';

import '../support/test_bus.dart';

void main() {
  late TestBus bus;
  setUp(() async => bus = await .open());
  tearDown(() => bus.close());

  Future<bool?> read({
    Map<String, String>? environment,
    Duration timeout = const Duration(seconds: 5),
  }) => readSessionBusFlag(
    service: 'org.a11y.Bus',
    path: '/org/a11y/bus',
    interface: 'org.a11y.Status',
    property: 'IsEnabled',
    environment: environment ?? bus.environment,
    timeout: timeout,
  );

  for (final (value, expected) in [
    (0, false),
    (1, true),
    // Not allowed, and yet not 0
    (0x100, true),
    (0x10000, true),
    (0x1000000, true),
  ]) {
    test('reads the flag $value', () async {
      bus.answer([
        [...kBusAccepts, ...kBusName, ...busFlag(value)],
      ]);
      expect(await read(), expected);
    });
  }

  test('asks as D-Bus wants it, and goes away', () async {
    bus.answer([kBusAccepts, kBusName, busFlag(1)]);
    expect(await read(), isTrue);
    await bus.hasGone.future;
    List<int> text(String text) => [
      ...busNumber(text.length),
      ...ascii.encode(text),
      0,
    ];
    List<int> pad(List<int> bytes) => [
      ...bytes,
      ...List.filled(-bytes.length % 8, 0),
    ];
    List<int> field(int code, String type, String value) => [
      code,
      ...[1, ...ascii.encode(type), 0],
      ...text(value),
    ];
    const service = 'org.freedesktop.DBus';
    final hello = [
      ...pad(field(1, 'o', '/org/freedesktop/DBus')),
      ...pad(field(2, 's', service)),
      ...pad(field(3, 's', 'Hello')),
      ...field(6, 's', service),
    ];
    final get = [
      ...pad(field(1, 'o', '/org/a11y/bus')),
      ...pad(field(2, 's', '$service.Properties')),
      ...pad(field(3, 's', 'Get')),
      ...pad(field(6, 's', 'org.a11y.Bus')),
      ...[8, 1, 0x67, 0], // g
      ...[2, ...ascii.encode('ss'), 0],
    ];
    // org.a11y.Status is 15 long, so that no space comes behind its end.
    final body = [...text('org.a11y.Status'), ...text('IsEnabled')];
    expect(bus.heard.takeBytes(), [
      0,
      ...ascii.encode('AUTH EXTERNAL\r\nDATA\r\nBEGIN\r\n'),
      ...pad([
        ...[0x6c, 1, 2, 1],
        ...busNumber(0),
        ...busNumber(1),
        ...busNumber(hello.length),
        ...hello,
      ]),
      ...pad([
        ...[0x6c, 1, 2, 1],
        ...busNumber(body.length),
        ...busNumber(2),
        ...busNumber(get.length),
        ...get,
      ]),
      ...body,
    ]);
  });

  test('the answer can come in pieces, between others', () async {
    final all = [
      ...kBusAccepts,
      ...kBusName,
      // A signal
      ...busMessage(4, [1, 0x62, 0, 0, ...busNumber(0)], fields: 16),
      ...busFlag(1),
    ];
    bus.answer([
      for (var i = 0; i < all.length; i += 7)
        all.sublist(i, i + 7 > all.length ? all.length : i + 7),
    ]);
    expect(await read(), isTrue);
  });

  test('says no more before the bus has let it in', () async {
    bus.server.listen((socket) async {
      socket.listen(bus.heard.add);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(bus.heard.takeBytes(), [
        0,
        ...ascii.encode('AUTH EXTERNAL\r\nDATA\r\n'),
      ]);
      socket.add([...kBusAccepts, ...kBusName, ...busFlag(1)]);
    });
    expect(await read(), isTrue);
  });

  test('is let in at once by a bus that asks no more', () async {
    bus.answer([ascii.encode('OK 0123\r\n'), kBusName, busFlag(1)]);
    expect(await read(), isTrue);
  });

  test('the numbers can be the other way round', () async {
    bus.answer([kBusAccepts, kBusName, busFlag(1, endian: .big)]);
    expect(await read(), isTrue);
  });

  for (final (name, chunks) in [
    ('an error', [kBusAccepts, kBusName, busMessage(3, List.filled(8, 1))]),
    (
      'an error that looks like a flag',
      [
        kBusAccepts,
        kBusName,
        busMessage(3, [1, 0x62, 0, 0, ...busNumber(1)]),
      ],
    ),
    (
      'no error for the name',
      [kBusAccepts, busMessage(3, []), busMessage(3, [])],
    ),
    ('a value of another type', [kBusAccepts, kBusName, busFlag(1, type: 'u')]),
    (
      'a longer value',
      [
        kBusAccepts,
        kBusName,
        busMessage(2, [...List.filled(8, 0), 1, 0x62, 0, 0, 1, 0, 0, 0]),
      ],
    ),
    (
      'one behind a message that is too long',
      [
        kBusAccepts,
        kBusName,
        busMessage(4, List.filled(16385, 1), fields: 16),
        busFlag(1),
      ],
    ),
    (
      'a refusal',
      [ascii.encode('DATA\r\nREJECTED EXTERNAL\r\n'), kBusName, busFlag(1)],
    ),
  ]) {
    test('$name is no answer', () async {
      bus.answer(chunks);
      expect(await read(), isNull);
      await bus.hasGone.future;
    });
  }

  test('a bus that ends is no answer', () async {
    bus.server.listen((socket) {
      socket
        ..listen((_) {})
        ..add([...kBusAccepts, ...kBusName])
        ..close();
    });
    expect(await read(), isNull);
  });

  // Longer than all that is asked for.
  for (final (name, chunks) in [
    ('a line', [List.filled(17000, 0x41)]),
    ('a message', [kBusAccepts, busMessage(2, [], length: 0xffffffff)]),
    ('a header', [kBusAccepts, busMessage(2, [], fieldsLength: 0xfffffff0)]),
  ]) {
    test('$name without an end is not waited for', () async {
      bus.answer(chunks);
      final watch = Stopwatch()..start();
      expect(await read(), isNull);
      expect(watch.elapsed, lessThan(const Duration(seconds: 4)));
    });
  }

  test('a long signal does not disturb it', () async {
    bus.answer([
      kBusAccepts,
      kBusName,
      busMessage(4, List.filled(16384, 1), fields: 16),
      busFlag(1),
    ]);
    expect(await read(), isTrue);
  });

  test('nobody hears of a bus that hangs up', () async {
    bus.server.listen((socket) => socket.destroy());
    for (var i = 0; i < 50; i++) {
      expect(await read(), isNull);
    }
  });

  test('it waits two seconds when nothing else is said', () async {
    final waits = <Duration>[];
    await runZoned(
      () => readSessionBusFlag(
        service: 'a',
        path: '/a',
        interface: 'a',
        property: 'a',
        environment: {'DBUS_SESSION_BUS_ADDRESS': 'unix:path=${bus.path}-none'},
      ),
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          waits.add(duration);
          return parent.createTimer(zone, duration, callback);
        },
      ),
    );
    expect(waits, [const Duration(seconds: 2)]);
  });

  test('it does not wait longer than it has to', () async {
    bus.answer([kBusAccepts, kBusName]);
    expect(await read(timeout: const Duration(milliseconds: 30)), isNull);
    await bus.hasGone.future;
  });

  test('it finds the place of the bus', () async {
    bus.answer([kBusAccepts, kBusName, busFlag(1)]);
    Future<bool?> readAt(String address) =>
        read(environment: {'DBUS_SESSION_BUS_ADDRESS': address});
    expect(
      await readAt('tcp:host=localhost;unix:guid=1,path=${bus.path}'),
      isTrue,
    );
    bus.hasGone = Completer();
    expect(
      await readAt('unix:path=${bus.path.replaceAll('b', '%62')}'),
      isTrue,
    );
    bus.hasGone = Completer();
    expect(await read(environment: {'XDG_RUNTIME_DIR': bus.directory}), isTrue);
    bus.hasGone = Completer();
    // Where nobody listens the next place counts.
    expect(
      await readAt('unix:path=${bus.path}-none;unix:path=${bus.path}'),
      isTrue,
    );
    bus.hasGone = Completer();
    expect(
      await read(
        environment: {
          'DBUS_SESSION_BUS_ADDRESS': '',
          'XDG_RUNTIME_DIR': bus.directory,
        },
      ),
      isTrue,
    );
    expect(await readAt('unix:path=${bus.path}-none'), isNull);
    expect(await readAt('unix:path=%zz;unix:path=%FF'), isNull);
    expect(await readAt('tcp:path=${bus.path}'), isNull);
    expect(await readAt(''), isNull);
    expect(await read(environment: {}), isNull);
  });

  test('its place can have a name without a file', () async {
    final name = 'fonaco-test-$pid';
    final hidden = await ServerSocket.bind(
      InternetAddress('@$name', type: InternetAddressType.unix),
      0,
    );
    addTearDown(hidden.close);
    hidden.listen((socket) {
      socket
        ..listen((_) {})
        ..add([...kBusAccepts, ...kBusName, ...busFlag(1)]);
    });
    expect(
      await read(
        environment: {'DBUS_SESSION_BUS_ADDRESS': 'unix:abstract=$name'},
      ),
      isTrue,
    );
  }, testOn: 'linux');
}
