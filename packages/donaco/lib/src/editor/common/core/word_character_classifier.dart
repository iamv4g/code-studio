import '../../../base/common/char_code.dart';
import 'character_classifier.dart';

enum WordCharacterClass { regular, whitespace, wordSeparator }

/// A part of a line that a [WordSegmenter] found.
class const WordSegment({
  required final String segment,

  /// Where the segment starts in the line.
  required final int index,

  /// Whether the segment is a word, and not white space or punctuation.
  required final bool isWordLike,
});

/// Splits a line into words and what is between them.
typedef WordSegmenter = Iterable<WordSegment> Function(String line);

/// Knows which characters separate words.
class WordCharacterClassifier(
  final String _wordSeparators, [
  final List<String> intlSegmenterLocales = const [],
]) {
  /// Classifiers are kept for the last ten sets of separators and locales.
  factory forSeparators(
    String wordSeparators, [
    List<String> intlSegmenterLocales = const [],
  ]) {
    final last = _last;
    if (last != null &&
        last._wordSeparators == wordSeparators &&
        last.intlSegmenterLocales.isEmpty &&
        intlSegmenterLocales.isEmpty) {
      // Every move by a word asks, and mostly for the same separators.
      return last;
    }

    final key = '$wordSeparators/${intlSegmenterLocales.join(',')}';
    final result =
        _cache.remove(key) ??
        WordCharacterClassifier(wordSeparators, intlSegmenterLocales);
    _cache[key] = result;
    if (_cache.length > 10) {
      _cache.remove(_cache.keys.first);
    }
    return _last = result;
  }

  static final Map<String, WordCharacterClassifier> _cache = {};

  /// The one that was asked for last, which is also the last of [_cache].
  static WordCharacterClassifier? _last;

  /// Creates a segmenter for locales, or null if it cannot.
  ///
  /// Upstream uses `Intl.Segmenter`, which Dart does not have. An application
  /// that offers the option `wordSegmenterLocales` sets this before the first
  /// classifier with locales is used. Without it the locales have no effect.
  static WordSegmenter? Function(List<String> locales)? createSegmenter;

  final CharacterClassifier _classifier = _createClassifier(_wordSeparators);
  late final WordSegmenter? _segmenter = intlSegmenterLocales.isEmpty
      ? null
      : createSegmenter?.call(intlSegmenterLocales);
  String? _cachedLine;
  List<WordSegment> _cachedSegments = const [];

  static CharacterClassifier _createClassifier(String wordSeparators) {
    final classifier = CharacterClassifier(WordCharacterClass.regular.index);
    for (final charCode in wordSeparators.codeUnits) {
      classifier.set(charCode, WordCharacterClass.wordSeparator.index);
    }

    return classifier
      ..set(CharCode.space, WordCharacterClass.whitespace.index)
      ..set(CharCode.tab, WordCharacterClass.whitespace.index);
  }

  WordCharacterClass get(int charCode) =>
      WordCharacterClass.values[_classifier.get(charCode)];

  WordSegment? findPrevIntlWordBeforeOrAtOffset(String line, int offset) {
    WordSegment? candidate;
    for (final segment in _getIntlSegmenterWordsOnLine(line)) {
      if (segment.index > offset) {
        break;
      }
      candidate = segment;
    }
    return candidate;
  }

  WordSegment? findNextIntlWordAtOrAfterOffset(String lineContent, int offset) {
    for (final segment in _getIntlSegmenterWordsOnLine(lineContent)) {
      if (segment.index < offset) {
        continue;
      }
      return segment;
    }
    return null;
  }

  List<WordSegment> _getIntlSegmenterWordsOnLine(String line) {
    final segmenter = _segmenter;
    if (segmenter == null) {
      return const [];
    }

    // Check if the line has changed from the previous call
    if (_cachedLine != line) {
      _cachedLine = line;
      _cachedSegments = [
        for (final segment in segmenter(line))
          if (segment.isWordLike) segment,
      ];
    }
    return _cachedSegments;
  }
}
