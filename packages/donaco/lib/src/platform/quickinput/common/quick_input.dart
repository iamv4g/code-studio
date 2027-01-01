/// One of the entries of a list that the user picks from.
class const QuickPickItem<T extends Object>({
  required final T value,
  required final String label,

  /// What stands beside the label in a weaker color.
  final String? description,
});

/// Shows lists to pick from. The application implements it, as it does the dialogs.
abstract interface class IQuickInputService {
  /// Lets the user pick one of [items], and returns its value, or null if the user
  /// cancels, in whatever way.
  ///
  /// [placeholder] says what the list is for. [active], which is one of [items], is the
  /// entry that the keyboard is at when the list opens.
  Future<T?> pick<T extends Object>(
    List<QuickPickItem<T>> items, {
    required String placeholder,
    QuickPickItem<T>? active,
  });
}

/// What an application implements in place of [IQuickInputService] if it can also ask
/// for a text. The commands that need that are switched off without it.
abstract interface class IQuickInputWithText implements IQuickInputService {
  /// Asks for a text, and returns it, or null if the user cancels, in whatever way.
  ///
  /// [check] is called with each change. What it returns says what is wrong, and then
  /// the text is not taken; null is for one that is right.
  Future<String?> input({
    required String placeholder,
    required String? Function(String text) check,
  });
}
