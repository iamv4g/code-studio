import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages/supports.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:test/test.dart';

import '../core/test_language_id_codec.dart';

void main() {
  /// `ab` and `cd` in language 1, `efg` in language 0, `h` in language 1.
  LineTokens create() => LineTokens(
    .fromList([
      2, 1, //
      4, 1 | StandardTokenType.string.index << kTokenTypeOffset,
      7, 0,
      8, 1,
    ]),
    'abcdefgh',
    TestLanguageIdCodec(),
  );

  test('atOffset takes the tokens of the same language around the offset', () {
    final line = create();
    expect(
      [
        for (var i = 0; i < 9; i++)
          () {
            final scope = ScopedLineTokens.atOffset(line, i);
            return (
              scope.lineContent,
              scope.languageId,
              scope.firstCharOffset,
              scope.lineLength,
              scope.tokenCount,
            );
          }(),
      ],
      [
        for (var i = 0; i < 4; i++) ('abcd', 'plaintext', 0, 4, 2),
        for (var i = 0; i < 3; i++) ('efg', 'null', 4, 3, 1),
        for (var i = 0; i < 2; i++) ('h', 'plaintext', 7, 1, 1),
      ],
    );
  });

  test('gives the tokens with offsets of its own', () {
    final line = create();
    final first = ScopedLineTokens.atOffset(line, 0);
    expect(first.languageIdCodec, same(line.languageIdCodec));
    expect(
      [for (var i = 0; i < 5; i++) first.findTokenIndexAtOffset(i)],
      [0, 0, 1, 1, 2],
    );
    expect(first.getStandardTokenType(0), StandardTokenType.other);
    expect(first.getStandardTokenType(1), StandardTokenType.string);

    final second = ScopedLineTokens.atOffset(line, 5);
    expect(second.findTokenIndexAtOffset(0), 0);
    expect(second.findTokenIndexAtOffset(-1), -1);
    expect(second.getStandardTokenType(-1), StandardTokenType.string);
    expect(second.getActualLineContentBefore(2), 'abcdef');
    expect(second.toIViewLineTokens().lineContent, 'efg');
    expect(second.toIViewLineTokens().getEndOffset(0), 3);
  });

  test('a line without tokens', () {
    final scope = ScopedLineTokens.atOffset(
      LineTokens(.new(0), '', TestLanguageIdCodec()),
      0,
    );
    expect(scope.languageId, 'null');
    expect(scope.lineContent, '');
    expect(scope.lineLength, 0);
    expect(scope.getStandardTokenType(0), StandardTokenType.other);
  });

  test('ignoreBracketsInToken', () {
    expect(
      StandardTokenType.values.where((type) => !ignoreBracketsInToken(type)),
      [StandardTokenType.other],
    );
  });

  test('getWordAtColumn looks to the left only at a boundary', () {
    List<int> scopesOf({required int column, required int start}) {
      final offsets = <int>[];
      final word = getWordAtColumn(column, column, (offset) {
        offsets.add(offset);
        return (offset: start, text: '    ', wordDefinition: RegExp(r'\w+'));
      });
      expect(word, isNull);
      return offsets;
    }

    expect(scopesOf(column: 4, start: 3), [3, 2]);
    expect(scopesOf(column: 4, start: 2), [3]);
    // There is nothing before the line.
    expect(scopesOf(column: 1, start: 0), [0]);
  });

  group('getWordAtColumn', () {
    final line = LineTokens(
      .fromList([3, 1, 6, 0, 9, 1]),
      'foobar b ',
      TestLanguageIdCodec(),
    );

    String? word(int column, [int? originalColumn, RegExp? definition]) {
      final word = getWordAtColumn(
        column,
        originalColumn ?? column,
        (offset) => ScopedLineTokens.atOffset(
          line,
          offset,
        ).getWordScope(definition ?? RegExp(r'\w+')),
      );
      return word == null ? null : '${word.startColumn} ${word.word}';
    }

    test('ends a word at a language boundary, and prefers the right', () {
      expect(
        [for (var i = 1; i < 11; i++) word(i)],
        [
          '1 foo', '1 foo', '1 foo', '4 bar', '4 bar', '4 bar', '4 bar', //
          '8 b', '8 b', null,
        ],
      );
    });

    test('takes the left when the right has no word', () {
      expect(word(4, 4, RegExp('foo')), '1 foo');
      // Not at a boundary
      expect(word(5, 5, RegExp('foo')), isNull);
    });

    test('each side has the word definition of its language', () {
      String? word(Map<String, String> definitions) =>
          getWordAtColumn(4, 4, (offset) {
            final scope = ScopedLineTokens.atOffset(line, offset);
            return scope.getWordScope(RegExp(definitions[scope.languageId]!));
          })?.word;
      expect(word({'plaintext': 'o+', 'null': 'x'}), 'oo');
      expect(word({'plaintext': 'x', 'null': 'ba'}), 'ba');
    });

    test('the word must contain the original column', () {
      expect(word(2, 4), '1 foo');
      expect(word(2, 5), isNull);
      expect(word(5, 4), '4 bar');
      expect(word(5, 3), isNull);
      // The right one does not contain it, the left one does.
      expect(word(4, 2), '1 foo');
    });
  });

  test('the word is where the scope says', () {
    final word = getWordAtColumn(
      7,
      7,
      (offset) => (offset: 5, text: 'a bc', wordDefinition: RegExp(r'\w+')),
    );
    expect(word, const WordAtPosition(word: 'a', startColumn: 6, endColumn: 7));
  });
}
