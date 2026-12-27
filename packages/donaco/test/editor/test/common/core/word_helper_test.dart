import 'package:donaco/src/editor/common/core/word_helper.dart';
import 'package:test/test.dart';

void main() {
  group('getWordAtText, not in upstream:', () {
    (String, int, int)? wordAt(
      String text,
      int column, {
      RegExp? wordDefinition,
      GetWordAtTextConfig config = const GetWordAtTextConfig(),
    }) => switch (getWordAtText(
      column,
      wordDefinition ?? kDefaultWordRegExp,
      text,
      0,
      config: config,
    )) {
      final word? => (word.word, word.startColumn, word.endColumn),
      null => null,
    };

    test('finds the word at a column', () {
      const text = 'foo -1.5e3 bar.baz';
      expect(wordAt(text, 1), ('foo', 1, 4));
      expect(wordAt(text, 4), ('foo', 1, 4));
      expect(wordAt(text, 5), ('-1.5e3', 5, 11));
      expect(wordAt(text, 15), ('bar', 12, 15));
      expect(wordAt(text, 16), ('baz', 16, 19));
      expect(wordAt('a  b', 3), null);
      expect(wordAt(text, 100), null);
    });

    group('searches from further back until that finds nothing:', () {
      (String, int, int)? search(
        String text,
        int column,
        String definition,
        int windowSize,
      ) => wordAt(
        text,
        column,
        wordDefinition: RegExp(definition),
        config: GetWordAtTextConfig(windowSize: windowSize),
      );

      test('the first search starts one window back', () {
        expect(search('ababa', 5, 'aba', 2), ('aba', 3, 6));
      });

      test('a search stops after the start of the one before', () {
        expect(search('abcdefgh', 6, r'\w{2}', 4), ('de', 4, 6));
      });

      test('a search does not stop at the start of the one before', () {
        const text = '"abcdefghijkl"';
        expect(search(text, 11, r'"[^"]*"|\w{2}', 4), (text, 1, 15));
      });

      test('the search from the start of the text is the last one', () {
        // One without the start of the one before would find 'bba'.
        expect(search('baaaabba', 9, 'a.|b..', 2), null);
      });
    });

    test('finds a word that is longer than the window', () {
      final word = 'a' * 100;
      expect(wordAt('x $word', 60), (word, 3, 103));
    });

    test('searches only a part of a long text', () {
      final text = 'word ' * 1000;
      expect(wordAt(text, 2502), ('word', 2501, 2505));
      expect(wordAt('a' * 1001, 1), ('a' * 501, 1, 502));
    });

    test('stops when the time is over', () {
      const config = GetWordAtTextConfig(timeBudget: 0);
      expect(wordAt('foo', 1, config: config), null);
    });

    test('a definition that matches an empty text ends', () {
      expect(wordAt('a  bc', 4, wordDefinition: RegExp('b*')), ('b', 4, 5));
      expect(wordAt('a  bc', 2, wordDefinition: RegExp('b*')), ('', 2, 2));
    });

    test('a unicode definition that matches an empty text ends', () {
      final definition = RegExp(r'\b', unicode: true);
      expect(wordAt('zAAB😀', 6, wordDefinition: definition), null);
      expect(wordAt('zAAB😀', 5, wordDefinition: definition), ('', 5, 5));
    });

    test('the default limits', () {
      const config = GetWordAtTextConfig();
      expect(config.maxLen, 1000);
      expect(config.windowSize, 15);
      expect(config.timeBudget, 150);
    });

    test('WordAtPosition is a value', () {
      WordAtPosition word(String word, int startColumn, int endColumn) =>
          WordAtPosition(
            word: word,
            startColumn: startColumn,
            endColumn: endColumn,
          );
      expect(word('a', 1, 2), word('a', 1, 2));
      expect(word('a', 1, 2).hashCode, word('a', 1, 2).hashCode);
      for (final other in [word('b', 1, 2), word('a', 0, 2), word('a', 1, 3)]) {
        expect(word('a', 1, 2), isNot(other));
        expect(word('a', 1, 2).hashCode, isNot(other.hashCode));
      }
    });
  });
}
