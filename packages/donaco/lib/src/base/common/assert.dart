import 'errors.dart';

/// Throws when [condition] is false: [error] if it is given, else a
/// [BugIndicatingError] with [message].
///
/// Upstream calls this `assert`, which is a statement in Dart that only runs
/// in development.
void assertThat(
  bool condition, {
  String message = 'unexpected state',
  Object? error,
}) {
  if (!condition) {
    // if error instance is provided, use it, otherwise create a new one
    throw error ?? BugIndicatingError('Assertion Failed: $message');
  }
}

/// Like [assertThat], but doesn't throw.
void softAssert(bool condition, [String message = 'Soft Assertion Failed']) {
  if (!condition) {
    onUnexpectedError(BugIndicatingError(message));
  }
}

/// Reports an error when [condition] returns false, and does not throw.
///
/// condition must be side-effect free!
void assertFn(bool Function() condition) {
  if (!condition()) {
    // Reevaluate `condition` again to make debugging easier
    condition();
    onUnexpectedError(BugIndicatingError('Assertion Failed'));
  }
}

/// Whether [predicate] holds for each item and the one after it.
bool checkAdjacentItems<T>(
  List<T> items,
  bool Function(T item1, T item2) predicate,
) {
  for (var i = 0; i < items.length - 1; i++) {
    if (!predicate(items[i], items[i + 1])) {
      return false;
    }
  }
  return true;
}
