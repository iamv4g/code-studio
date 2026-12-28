import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Reads a property that is true or false from a service on the D-Bus of the user.
///
/// Null if there is no bus, or no such service or property, or no answer within
/// [timeout]. A service that does not run is not started.
Future<bool?> readSessionBusFlag({
  required String service,
  required String path,
  required String interface,
  required String property,
  required Map<String, String> environment,
  Duration timeout = const Duration(seconds: 2),
}) async {
  final stop = Completer<Never>();
  final timer = Timer(
    timeout,
    () => stop.completeError(TimeoutException('No answer', timeout)),
  );
  Socket? socket;
  // Whether or not somebody waits for it any more.
  stop.future.ignore();
  try {
    socket = await _connect(_addressesOf(environment), stop.future);
    // The bus can close it while this writes.
    socket.done.ignore();
    return await Future.any([
      _ask(
        socket,
        _call(
          serial: 2,
          service: service,
          path: path,
          interface: 'org.freedesktop.DBus.Properties',
          method: 'Get',
          arguments: [interface, property],
        ),
      ),
      stop.future,
    ]);
  } on Exception {
    return null;
  } finally {
    timer.cancel();
    socket?.destroy();
  }
}

/// A connection to the first of [addresses] where somebody listens.
Future<Socket> _connect(
  Iterable<InternetAddress> addresses,
  Future<Never> stop,
) async {
  for (final address in addresses) {
    final task = await Socket.startConnect(address, 0);
    try {
      return await Future.any([task.socket, stop]);
    } on SocketException {
      task.cancel();
    } on TimeoutException {
      task.cancel();
      rethrow;
    }
  }
  throw const SocketException('No bus');
}

/// Where the bus can listen on this machine.
Iterable<InternetAddress> _addressesOf(Map<String, String> environment) sync* {
  final places = environment['DBUS_SESSION_BUS_ADDRESS'] ?? '';
  if (places.isEmpty) {
    if (environment['XDG_RUNTIME_DIR'] case final directory?) {
      yield InternetAddress('$directory/bus', type: .unix);
    }
    return;
  }
  for (final place in places.split(';')) {
    if (place.startsWith('unix:')) {
      for (final part in place.substring('unix:'.length).split(',')) {
        final name = switch (part.split('=')) {
          ['path', final path] => path,
          ['abstract', final name] => '@$name',
          _ => null,
        };
        if (name == null) {
          continue;
        }
        if (_decode(name) case final path?) {
          yield InternetAddress(path, type: .unix);
        }
      }
    }
  }
}

/// [text] with the characters that it has as `%20`, or null if it is wrong.
String? _decode(String text) {
  try {
    return Uri.decodeComponent(text);
  } on ArgumentError {
    return null;
  } on FormatException {
    return null;
  }
}

/// What the bus answers to [call], which has the second serial number.
Future<bool?> _ask(Socket socket, Uint8List call) async {
  final answers = _Reader(socket);
  // The bus sees who we are by the socket.
  socket.add([0, ...ascii.encode('AUTH EXTERNAL\r\nDATA\r\n')]);
  while (true) {
    final line = await answers.readLine();
    if (line.startsWith('OK')) {
      break;
    }
    if (!line.startsWith('DATA')) {
      return null;
    }
  }
  socket
    ..add(ascii.encode('BEGIN\r\n'))
    ..add(
      _call(
        serial: 1,
        service: 'org.freedesktop.DBus',
        path: '/org/freedesktop/DBus',
        interface: 'org.freedesktop.DBus',
        method: 'Hello',
      ),
    )
    ..add(call);
  // The first answer is for `Hello`. There can be signals in between.
  var count = 0;
  while (true) {
    final (:kind, :body) = await answers.readMessage();
    const isReturn = 2, isError = 3;
    if (kind == isReturn || kind == isError) {
      count++;
      if (count == 2) {
        return kind == isReturn ? _flagOf(body) : null;
      }
    }
  }
}

/// A call as D-Bus has it on the wire, with texts as its only arguments.
Uint8List _call({
  required int serial,
  required String service,
  required String path,
  required String interface,
  required String method,
  List<String> arguments = const [],
}) {
  final body = _Writer();
  arguments.forEach(body.addText);
  final fields = _Writer();
  void addField(int code, String type, void Function() addValue) {
    fields
      ..align(8)
      ..addByte(code)
      ..addSignature(type);
    addValue();
  }

  addField(1, 'o', () => fields.addText(path));
  addField(2, 's', () => fields.addText(interface));
  addField(3, 's', () => fields.addText(method));
  addField(6, 's', () => fields.addText(service));
  if (arguments.isNotEmpty) {
    addField(8, 'g', () => fields.addSignature('s' * arguments.length));
  }
  const littleEndian = 0x6c, isCall = 1, doesNotStart = 2, version = 1;
  final message = _Writer()
    ..addByte(littleEndian)
    ..addByte(isCall)
    ..addByte(doesNotStart)
    ..addByte(version)
    ..addNumber(body.length)
    ..addNumber(serial)
    ..addNumber(fields.length)
    ..addAll(fields)
    ..align(8)
    ..addAll(body);
  return message.takeBytes();
}

/// Writes values as D-Bus lays them out: each begins at a multiple of its size.
///
/// The fields of a message begin at a multiple of 8, so that they can be written
/// apart from it.
class _Writer() {
  final _bytes = BytesBuilder();

  int get length => _bytes.length;
  Uint8List takeBytes() => _bytes.takeBytes();

  void addByte(int value) => _bytes.addByte(value);

  void addAll(_Writer other) => _bytes.add(other._bytes.toBytes());

  void align(int size) {
    while (_bytes.length % size != 0) {
      addByte(0);
    }
  }

  void addNumber(int value) {
    align(4);
    _bytes.add(
      Uint8List(4)..buffer.asByteData().setUint32(0, value, Endian.little),
    );
  }

  void addText(String text) {
    final bytes = utf8.encode(text);
    addNumber(bytes.length);
    _bytes
      ..add(bytes)
      ..addByte(0);
  }

  void addSignature(String signature) => _bytes
    ..addByte(signature.length)
    ..add(ascii.encode(signature))
    ..addByte(0);
}

/// The value of a message that has only a variant with true or false: the type is a
/// text with its length before and a zero behind it, and one byte is empty.
bool? _flagOf(Uint8List body) => switch (body) {
  [1, 0x62, 0, _, final a, final b, final c, final d] => a | b | c | d != 0,
  _ => null,
};

/// Reads what comes in pieces that can end anywhere.
class _Reader(Stream<Uint8List> stream) {
  /// More than any answer has that is looked at here.
  static const _most = 16384;

  final _chunks = StreamIterator(stream);
  Uint8List _bytes = .new(0);

  Future<void> _readMore() async {
    if (!await _chunks.moveNext()) {
      throw const SocketException.closed();
    }
    _bytes = .fromList([..._bytes, ..._chunks.current]);
  }

  Future<Uint8List> _read(int length) async {
    _check(length);
    while (_bytes.length < length) {
      await _readMore();
    }
    final bytes = _bytes.sublist(0, length);
    _bytes = _bytes.sublist(length);
    return bytes;
  }

  static void _check(int length) {
    if (length > _most) {
      throw const SocketException('Too long');
    }
  }

  Future<String> readLine() async {
    const lineFeed = 0x0a;
    var end = _bytes.indexOf(lineFeed);
    while (end == -1) {
      _check(_bytes.length);
      await _readMore();
      end = _bytes.indexOf(lineFeed);
    }
    return .fromCharCodes(await _read(end + 1));
  }

  Future<({int kind, Uint8List body})> readMessage() async {
    final header = ByteData.sublistView(await _read(16));
    final endian = header.getUint8(0) == 0x6c ? Endian.little : Endian.big;
    final fieldsLength = header.getUint32(12, endian);
    // The body begins at a multiple of 8.
    await _read(fieldsLength + -fieldsLength % 8);
    return (
      kind: header.getUint8(1),
      body: await _read(header.getUint32(4, endian)),
    );
  }
}
