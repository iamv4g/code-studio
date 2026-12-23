import 'package:donaco/src/editor/common/core/word_character_classifier.dart';
import 'package:donaco/src/editor/common/core/word_helper.dart';
import 'package:test/test.dart';

void main() {
  group('WordCharacterClassifier, not in upstream:', () {
    tearDown(() => WordCharacterClassifier.createSegmenter = null);

    test('knows separators and white space', () {
      final classifier = WordCharacterClassifier(kUsualWordSeparators);
      expect(classifier.get(0x61), WordCharacterClass.regular);
      expect(classifier.get(0x4e00), WordCharacterClass.regular);
      expect(classifier.get(0x20), WordCharacterClass.whitespace);
      expect(classifier.get(0x09), WordCharacterClass.whitespace);
      for (final separator in kUsualWordSeparators.codeUnits) {
        expect(classifier.get(separator), WordCharacterClass.wordSeparator);
      }
    });

    test('white space stays white space when it is a separator', () {
      final classifier = WordCharacterClassifier(' \t');
      expect(classifier.get(0x20), WordCharacterClass.whitespace);
      expect(classifier.get(0x09), WordCharacterClass.whitespace);
    });

    test('forSeparators keeps the last ten', () {
      WordCharacterClassifier create(int i) =>
          WordCharacterClassifier.forSeparators('$i');
      final first = create(0);
      for (var i = 1; i < 10; i++) {
        create(i);
      }
      expect(create(0), same(first));
      create(10);
      expect(create(0), same(first));
      for (var i = 11; i < 21; i++) {
        create(i);
      }
      expect(create(0), isNot(same(first)));
      expect(
        WordCharacterClassifier.forSeparators('0', ['ja']),
        isNot(same(create(0))),
      );
    });

    test('without a segmenter the locales have no effect', () {
      final classifier = WordCharacterClassifier('', ['ja']);
      expect(classifier.findPrevIntlWordBeforeOrAtOffset('a b', 2), null);
      expect(classifier.findNextIntlWordAtOrAfterOffset('a b', 0), null);
    });

    test('segments a line once', () {
      final calls = <String>[];
      WordCharacterClassifier.createSegmenter = (locales) {
        calls.add('$locales');
        return (line) {
          calls.add(line);
          return [
            for (final match in RegExp(r'\w+|\W+').allMatches(line))
              WordSegment(
                segment: match[0]!,
                index: match.start,
                isWordLike: match[0]!.trim().isNotEmpty,
              ),
          ];
        };
      };
      final classifier = WordCharacterClassifier('', ['ja', 'zh']);
      expect(calls, isEmpty);
      int? previous(String line, int offset) =>
          classifier.findPrevIntlWordBeforeOrAtOffset(line, offset)?.index;
      int? next(String line, int offset) =>
          classifier.findNextIntlWordAtOrAfterOffset(line, offset)?.index;
      expect(previous('ab cd', 2), 0);
      expect(previous('ab cd', 3), 3);
      expect(previous(' ab', 0), null);
      expect(next(' ab', 0), 1);
      expect(next(' ab', 1), 1);
      expect(next(' ab', 2), null);
      expect(calls, ['[ja, zh]', 'ab cd', ' ab']);
      expect(WordCharacterClassifier('').intlSegmenterLocales, isEmpty);
    });
  });
}
