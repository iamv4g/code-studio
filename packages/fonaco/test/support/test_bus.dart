import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// The number [value] in four bytes.
List<int> busNumber(int value, [Endian endian = Endian.little]) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, value, endian);

/// A message of the bus. The [fields] of its header are not looked at.
List<int> busMessage(
  int kind,
  List<int> body, {
  int fields = 13,

  /// Other lengths than those that are true.
  int? length,
  int? fieldsLength,
  Endian endian = Endian.little,
}) => [
  endian == Endian.little ? 0x6c : 0x42,
  ...[kind, 0, 1],
  ...busNumber(length ?? body.length, endian),
  ...busNumber(7, endian),
  ...busNumber(fieldsLength ?? fields, endian),
  ...List.filled((fields + 7) ~/ 8 * 8, 9),
  ...body,
];

/// The answer to `Hello`: a name, which is as long as a flag.
final kBusName = busMessage(2, [...busNumber(3), ...ascii.encode(':1\x00'), 0]);

List<int> busFlag(int value, {String type = 'b', Endian endian = .little}) =>
    busMessage(2, [
      ...[1, ...ascii.encode(type), 0, 0],
      ...busNumber(value, endian),
    ], endian: endian);

/// With this a bus lets a caller in that has said who it is.
final List<int> kBusAccepts = ascii.encode('DATA\r\nOK 0123456789abcdef\r\n');

/// A place where a bus listens, with nothing behind it but what a test says.
class TestBus._(final Directory _directory, final ServerSocket server) {
  static Future<TestBus> open() async {
    // The place of a socket may have only about 100 characters.
    final directory = Directory.systemTemp.path.length < 60
        ? Directory.systemTemp.createTempSync('bus')
        : Directory('/tmp').createTempSync('bus');
    final server = await ServerSocket.bind(
      InternetAddress('${directory.path}/bus', type: .unix),
      0,
    );
    return ._(directory, server);
  }

  Future<void> close() async {
    await server.close();
    _directory.deleteSync(recursive: true);
  }

  String get directory => _directory.path;
  String get path => '$directory/bus';
  Map<String, String> get environment => {
    'DBUS_SESSION_BUS_ADDRESS': 'unix:path=$path',
  };

  /// All that it was told.
  final heard = BytesBuilder();

  /// Whether its caller has gone.
  Completer<void> hasGone = Completer();

  /// Answers with [chunks], one after the other.
  void answer(List<List<int>> chunks) => server.listen((socket) async {
    socket.listen(heard.add, onDone: hasGone.complete, onError: (Object _) {});
    try {
      for (final chunk in chunks) {
        socket.add(chunk);
        await socket.flush();
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
    } on SocketException {
      // The caller has gone before.
    }
  });
}
