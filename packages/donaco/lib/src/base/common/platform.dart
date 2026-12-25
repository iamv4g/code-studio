import 'dart:async';

import 'lifecycle.dart';

/// Whether this was compiled by dart2js, whose strings and regular expressions
/// are those of JavaScript. The engine then needs other ways to be fast than
/// the VM. The result must be the same.
const kIsDart2js = bool.fromEnvironment('dart.tool.dart2js');

/// The systems whose conventions the editor follows.
enum OperatingSystem { windows, macintosh, linux }

/// The system on which the user works.
///
/// Upstream finds it out by itself. This package cannot, because pure Dart
/// knows neither the process nor the browser, so the application sets it
/// before it uses the editor.
OperatingSystem operatingSystem = .linux;

bool get isWindows => operatingSystem == .windows;

/// Calls a function as soon as the event loop had a turn. Disposing of the
/// result cancels the call.
///
/// The default is a timer without a delay. A browser makes such timers wait
/// for 4 ms when one starts the other, and pure Dart has nothing better there.
/// So the view package, `fonaco` as well as `jonaco`, sets this when it runs in
/// a browser, for example to a function with `postMessage` as upstream has it.
IDisposable Function(void Function() callback) setTimeout0 = _callSoon;

IDisposable _callSoon(void Function() callback) =>
    _TimerDisposable(Timer(Duration.zero, callback));

/// Unlike the result of [toDisposable] it does not count as a leak: the timer
/// ends by itself.
class _TimerDisposable(final Timer _timer) implements IDisposable {
  @override
  void dispose() => _timer.cancel();
}
