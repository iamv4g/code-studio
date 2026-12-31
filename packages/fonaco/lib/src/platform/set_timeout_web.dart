import 'dart:async';
import 'dart:collection';
import 'dart:js_interop';

import 'package:donaco/donaco.dart' show IDisposable;

/// Calls a function by a message to this page. A browser makes a timer wait for
/// 4 ms when timers start each other, a message does not wait.
const IDisposable Function(void Function() callback) kPlatformSetTimeout0 =
    _postCall;

/// Only for Windows.
const bool Function()? kPlatformHasMoreKeys = null;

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

/// One for each message that is on its way. Messages come in the order in which
/// they were sent.
final Queue<_PostedCall> _calls = Queue();

final _MessagePort _port = _openPort();

_MessagePort _openPort() {
  final channel = _MessageChannel();
  channel.port1.onmessage = ((JSAny? _) => _calls.removeFirst().run()).toJS;
  return channel.port2;
}

IDisposable _postCall(void Function() callback) {
  // As a timer does: the message comes in a zone of its own.
  final call = _PostedCall(Zone.current.bindCallbackGuarded(callback));
  _calls.add(call);
  _port.postMessage(null);
  return call;
}

/// Like the timer of `donaco` it does not count as a leak: the message comes in
/// any case.
class _PostedCall(var void Function()? _callback) implements IDisposable {
  void run() => _callback?.call();

  @override
  void dispose() => _callback = null;
}
