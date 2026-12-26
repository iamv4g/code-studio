import 'dart:async';

import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'dart:isolate';

/// Asks the VM itself, which only answers in a program that is not compiled
/// ahead of time.
final Future<(WebSocket, StreamIterator<Object?>)> _service = () async {
  final info = await Service.controlWebServer(
    enable: true,
    silenceOutput: true,
  );
  final uri = info.serverUri!;
  final socket = await WebSocket.connect(
    '${uri.replace(scheme: 'ws', path: '${uri.path}ws')}',
  );
  return (socket, StreamIterator<Object?>(socket));
}();

/// Collects all garbage and returns the bytes that are still in use.
Future<int> collect() async {
  final (socket, answers) = await _service;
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
  await answers.moveNext();
  final answer = jsonDecode(answers.current! as String) as Map<String, Object?>;
  if (answer case {
    'result': {
      'memoryUsage': {
        'heapUsage': final int heap,
        'externalUsage': final int external,
      },
    },
  }) {
    return heap + external;
  }
  throw StateError('$answer');
}

Future<void> close() async => (await _service).$1.close();
