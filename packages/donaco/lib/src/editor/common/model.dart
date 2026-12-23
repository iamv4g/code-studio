import 'core/range.dart';
import 'core/word_character_classifier.dart';

/// The default end of line to use when instantiating models.
enum DefaultEndOfLine {
  /// Use line feed (`\n`) as the end of line character.
  lf,

  /// Use carriage return and line feed (`\r\n`) as the end of line character.
  crlf,
}

/// A match of a search, with the matched text and its groups if they were
/// asked for.
class const FindMatch(final Range range, final List<String?>? matches);

/// Text snapshot that works like an iterator.
abstract interface class ITextSnapshot {
  /// Returns the next part of the text, of roughly 64 KB, or null when finished.
  String? read();
}

class const SearchData(
  /// The regex to search for.
  final RegExp regex,

  /// The word separator classifier.
  final WordCharacterClassifier? wordSeparators,

  /// The simple string to search for (if possible).
  final String? simpleSearch,
);
