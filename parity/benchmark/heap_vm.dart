import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'dart:isolate';

/// Asks the VM itself, which only answers in a program that is not compiled
/// ahead of time.
final Future<WebSocket> _service = () async {
  final info = await Service.controlWebServer(
    enable: true,
    silenceOutput: true,
  );
  final uri = info.serverUri!;
  final socket = await WebSocket.connect(
    '${uri.replace(scheme: 'ws', path: '${uri.path}ws')}',
  );
  socket.listen((answer) => _bytes.complete(_bytesInUse(answer as String)));
  return socket;
}();

/// For the answer that is on its way.
///
/// It takes only the number. The answer itself has 2 MB, and as long as anything
/// holds it, the next collection counts it as in use.
var _bytes = Completer<int>();

/// Collects all garbage and returns the bytes that are still in use.
Future<int> collect() async {
  final socket = await _service;
  _bytes = Completer();
  socket.add(
    jsonEncode({
      'jsonrpc': '2.0',
      'id': '1',
      'method': 'getAllocationProfile',
      'params': {
        'isolateId': Service.getIsolateId(Isolate.current),
        'gc': 'true',
      },
    }),
  );
  return _bytes.future;
}

int _bytesInUse(String answer) {
  if (jsonDecode(answer) case {
    'result': {
      'memoryUsage': {
        'heapUsage': final int heap,
        'externalUsage': final int external,
      },
    },
  }) {
    return heap + external;
  }
  throw StateError(answer);
}

Future<void> close() async => (await _service).close();
