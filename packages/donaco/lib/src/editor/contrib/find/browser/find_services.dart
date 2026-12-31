import 'field_history.dart';

/// The toggles of the find box.
typedef FindChoices = ({
  bool isRegex,
  bool wholeWord,
  bool matchCase,
  bool preserveCase,
});

/// Keeps what the user chose and searched for in the find box, for all editors. The
/// application can implement it, to have it again after a start.
abstract interface class IFindMemory {
  abstract FindChoices choices;

  /// What was searched for, the last one at the end. [FieldHistory] says how
  /// many the box keeps.
  abstract List<String> searches;

  /// The same for what took the place of a match.
  abstract List<String> replacements;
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

  @override
  List<String> searches = const [];

  @override
  List<String> replacements = const [];
}

/// The clipboard that the applications of a system share for what they search for, as
/// macOS has one. It is asked only while the option `find.globalFindClipboard` is on:
/// when the user begins a search, and each time the editor gets the keyboard while its
/// box is open. Another application can have changed it meanwhile.
abstract interface class IFindClipboard {
  /// Empty if there is nothing.
  Future<String> read();
  Future<void> write(String text);
}
