// Upstream: src/vs/editor/test/common/modes/supports/electricCharacter.test.ts

import 'package:donaco/src/editor/common/languages/supports/electric_character.dart';
import 'package:donaco/src/editor/common/languages/supports/rich_edit_brackets.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../modes_test_utils.dart';

const _kFakeLanguageId = 'test';

void main() {
  ElectricAction? testOnElectricCharacter(
    BracketElectricCharacterSupport electricCharacterSupport,
    List<TokenText> line,
    String character,
    int offset,
  ) => electricCharacterSupport.onElectricCharacter(
    character,
    createFakeScopedLineTokens(line),
    offset,
  );

  void testDoesNothing(
    BracketElectricCharacterSupport electricCharacterSupport,
    List<TokenText> line,
    String character,
    int offset,
  ) => expect(
    testOnElectricCharacter(electricCharacterSupport, line, character, offset),
    isNull,
  );

  void testMatchBracket(
    BracketElectricCharacterSupport electricCharacterSupport,
    List<TokenText> line,
    String character,
    int offset,
    String matchOpenBracket,
  ) => expect(
    testOnElectricCharacter(electricCharacterSupport, line, character, offset),
    (matchOpenBracket: matchOpenBracket),
  );

  group('Editor Modes - Auto Indentation', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('getElectricCharacters uses all sources and dedups', () {
      final sup = BracketElectricCharacterSupport(
        RichEditBrackets(_kFakeLanguageId, [
          (open: '{', close: '}'),
          (open: '(', close: ')'),
        ]),
      );

      expect(sup.electricCharacters, ['}', ')']);
    });

    test('matchOpenBracket', () {
      final sup = BracketElectricCharacterSupport(
        RichEditBrackets(_kFakeLanguageId, [
          (open: '{', close: '}'),
          (open: '(', close: ')'),
        ]),
      );

      testDoesNothing(sup, [(text: '\t{', type: .other)], '\t', 1);
      testDoesNothing(sup, [(text: '\t{', type: .other)], '\t', 2);
      testDoesNothing(sup, [(text: '\t\t', type: .other)], '{', 3);

      testDoesNothing(sup, [(text: '\t}', type: .other)], '\t', 1);
      testDoesNothing(sup, [(text: '\t}', type: .other)], '\t', 2);
      testMatchBracket(sup, [(text: '\t\t', type: .other)], '}', 3, '}');
    });
  });

  group('BracketElectricCharacterSupport', () {
    test('without brackets', () {
      for (final brackets in [null, RichEditBrackets(_kFakeLanguageId, [])]) {
        final sup = BracketElectricCharacterSupport(brackets);
        expect(sup.electricCharacters, isEmpty);
        testDoesNothing(sup, [(text: '\t', type: .other)], '}', 2);
      }
    });

    test('the last character of a word is electric', () {
      final sup = BracketElectricCharacterSupport(
        RichEditBrackets(_kFakeLanguageId, [
          (open: 'if', close: 'END'),
          (open: 'do', close: 'od'),
        ]),
      );
      expect(sup.electricCharacters, ['d']);
      testMatchBracket(sup, [(text: '  EN', type: .other)], 'D', 5, 'end');
      testDoesNothing(sup, [(text: 'a en', type: .other)], 'd', 5);
      // Only the text before the column counts.
      testMatchBracket(sup, [(text: 'en{', type: .other)], 'd', 3, 'end');
    });

    test('a bracket that only the regular expression finds', () {
      final sup = BracketElectricCharacterSupport(
        RichEditBrackets(_kFakeLanguageId, [(open: 'α', close: 'σ')]),
      );
      // It ignores the case, and both forms of the letter have the same capital
      // one. As upstream, what is not in the table counts as a closing bracket.
      testMatchBracket(sup, [(text: ' ', type: .other)], 'ς', 2, 'ς');
      testMatchBracket(sup, [(text: ' ', type: .other)], 'Σ', 2, 'σ');
      testDoesNothing(sup, [(text: ' ', type: .other)], 'Α', 2);
    });

    test('a bracket in a string or a comment does nothing', () {
      final sup = BracketElectricCharacterSupport(
        RichEditBrackets(_kFakeLanguageId, [(open: '{', close: '}')]),
      );
      testMatchBracket(sup, [(text: ' ', type: .other)], '}', 2, '}');
      testDoesNothing(sup, [(text: ' ', type: .string)], '}', 2);
      testDoesNothing(sup, [(text: ' ', type: .comment)], '}', 2);
      testDoesNothing(sup, [(text: ' ', type: .regEx)], '}', 2);
    });
  });
}
