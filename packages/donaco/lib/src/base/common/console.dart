import 'dart:async';

/// Tells developers about a likely mistake, as `console.warn` does upstream,
/// together with the place that [stackTrace] names.
///
/// It is printed, so that an application can take it with a zone of its own.
void consoleWarn(String message, StackTrace stackTrace) =>
    Zone.current.print('$message\n$stackTrace');
