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

    test('WordAtPosition is a value', () {
      WordAtPosition word(String word) =>
          WordAtPosition(word: word, startColumn: 1, endColumn: 2);
      expect(word('a'), word('a'));
      expect(word('a').hashCode, word('a').hashCode);
      expect(word('a'), isNot(word('b')));
    });
  });
}
