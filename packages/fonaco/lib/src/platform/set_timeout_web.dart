import 'dart:async';
import 'dart:js_interop';

import 'package:donaco/donaco.dart' show IDisposable;

/// Calls a function by a message to this page. A browser makes a timer wait for
/// 4 ms when timers start each other, a message does not wait.
const IDisposable Function(void Function() callback) kPlatformSetTimeout0 =
    _postCall;

@JS('MessageChannel')
extension type _MessageChannel._(JSObject _) implements JSObject {
  external new();
  external _MessagePort get port1;
  external _MessagePort get port2;
}

extension type _MessagePort._(JSObject _) implements JSObject {
  external set onmessage(JSFunction handler);
  external void postMessage(JSAny? message);
}

int _lastId = 0;
final Map<int, void Function()> _waiting = {};

final _MessagePort _port = _openPort();

_MessagePort _openPort() {
  final channel = _MessageChannel();
  channel.port1.onmessage = ((_MessageEvent event) {
    _waiting.remove(event.data.toDartInt)?.call();
  }).toJS;
  return channel.port2;
}

extension type _MessageEvent._(JSObject _) implements JSObject {
  external JSNumber get data;
}

IDisposable _postCall(void Function() callback) {
  final id = ++_lastId;
  // As a timer does: the message comes in a zone of its own.
  _waiting[id] = Zone.current.bindCallbackGuarded(callback);
  _port.postMessage(id.toJS);
  return _PostedCall(id);
}

/// Like the timer of `donaco` it does not count as a leak: the message comes in
/// any case.
class _PostedCall(final int _id) implements IDisposable {
  @override
  void dispose() => _waiting.remove(_id);
}
