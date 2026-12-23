import 'dart:async';

/// Receives an error and its stack trace.
///
/// An upstream error carries its stack. In Dart `catch` gives it separately.
typedef ErrorListener = void Function(Object error, StackTrace stackTrace);

// Avoid circular dependency on EventEmitter by implementing a subset of the
// interface.
class ErrorHandler {
  /// Called with every unexpected error, before the listeners.
  ///
  /// The default throws the error later, so that it becomes an uncaught one
  /// and the caller continues.
  ErrorListener unexpectedErrorHandler = _throwLater;

  final List<ErrorListener> _listeners = [];

  static void _throwLater(Object error, StackTrace stackTrace) =>
      Timer.run(() => Error.throwWithStackTrace(error, stackTrace));

  /// Adds [listener] and returns the function that removes it.
  void Function() addListener(ErrorListener listener) {
    _listeners.add(listener);

    return () => _removeListener(listener);
  }

  void _emit(Object error, StackTrace stackTrace) {
    // A listener may add or remove listeners. As with `forEach` upstream, the
    // added ones are not called for this error.
    final length = _listeners.length;
    for (var i = 0; i < length && i < _listeners.length; i++) {
      _listeners[i](error, stackTrace);
    }
  }

  void _removeListener(ErrorListener listener) {
    final index = _listeners.indexOf(listener);
    if (index >= 0) {
      _listeners.removeAt(index);
    } else if (_listeners.isNotEmpty) {
      // Upstream's `splice(-1, 1)` removes the last one when called twice.
      _listeners.removeLast();
    }
  }

  void onUnexpectedError(Object error, [StackTrace? stackTrace]) {
    stackTrace ??= _stackTraceOf(error);
    unexpectedErrorHandler(error, stackTrace);
    _emit(error, stackTrace);
  }

  /// For external errors, we don't want the listeners to be called.
  void onUnexpectedExternalError(Object error, [StackTrace? stackTrace]) =>
      unexpectedErrorHandler(error, stackTrace ?? _stackTraceOf(error));

  /// An error that was reported without being thrown has no stack trace yet.
  static StackTrace _stackTraceOf(Object error) =>
      (error is Error ? error.stackTrace : null) ?? StackTrace.current;
}

final errorHandler = ErrorHandler();

/// This function should only be called with errors that indicate a bug in the
/// product. E.g. buggy extensions/invalid user-input/network issues should not
/// be able to trigger this code path. If they are, this indicates there is
/// also a bug in the product.
void onBugIndicatingError(Object error, [StackTrace? stackTrace]) =>
    errorHandler.onUnexpectedError(error, stackTrace);

void onUnexpectedError(Object error, [StackTrace? stackTrace]) {
  // ignore errors from cancelled promises
  if (error is! CancellationError) {
    errorHandler.onUnexpectedError(error, stackTrace);
  }
}

void onUnexpectedExternalError(Object error, [StackTrace? stackTrace]) {
  // ignore errors from cancelled promises
  if (error is! CancellationError) {
    errorHandler.onUnexpectedExternalError(error, stackTrace);
  }
}

/// Ends an operation that was canceled. It is no fault, and
/// [onUnexpectedError] ignores it.
class const CancellationError() implements Exception {
  @override
  String toString() => 'Canceled';
}

/// This error indicates a bug.
/// Do not throw this for invalid user input.
/// Only catch this error to recover gracefully from bugs.
class BugIndicatingError([String? message]) extends Error {
  // Upstream uses `||`, so that an empty message also gives the default.
  final String message = message == null || message.isEmpty
      ? 'An unexpected bug occurred.'
      : message;

  @override
  String toString() => 'BugIndicatingError: $message';
}
