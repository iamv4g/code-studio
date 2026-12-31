/// The toggles of the find box.
typedef FindChoices = ({
  bool isRegex,
  bool wholeWord,
  bool matchCase,
  bool preserveCase,
});

/// Keeps what the user chose in the find box for all editors. The application can
/// implement it, to have it again after a start.
abstract interface class IFindMemory {
  abstract FindChoices choices;
}

/// Keeps it as long as the application runs.
class FindMemory() implements IFindMemory {
  @override
  FindChoices choices = (
    isRegex: false,
    wholeWord: false,
    matchCase: false,
    preserveCase: false,
  );
}

/// The clipboard that the applications of a system share for what they search for, as
/// macOS has one. It is asked when the user begins a search and the option
/// `find.globalFindClipboard` is on, and never in between.
abstract interface class IFindClipboard {
  /// Empty if there is nothing.
  Future<String> read();
  Future<void> write(String text);
}
