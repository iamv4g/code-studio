/// Asks the user.
///
/// A label can have `&&` before the letter for the keyboard. A view that does
/// not use it removes the `&&`.
abstract interface class IDialogService {
  /// Asks the user for a yes or no, and returns whether it was the first.
  Future<bool> confirm({
    required String message,
    required String primaryButton,
    required String cancelButton,
  });

  /// Lets the user choose one of [buttons], and returns its value.
  ///
  /// Returns [cancelValue] if the user cancels, in whatever way.
  Future<T> prompt<T>({
    required String message,
    required List<({String label, T value})> buttons,
    required T cancelValue,
  });
}
