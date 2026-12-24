import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/brackets.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/small_immutable_set.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/tokenizer.dart';
import 'package:test/test.dart';

BracketTokens _create(List<CharacterPair> brackets) => .fromLanguage(
  ResolvedLanguageConfiguration('a', .new(brackets: brackets)),
  DenseKeyProvider(),
);

void main() {
  group('BracketTokens finds brackets of signs without a RegExp', () {
    test('unless one of them has something else', () {
      bool hasOnlySigns(String open) =>
          _create([(open: '{', close: '}'), (open: open, close: ')')])
              .hasOnlySigns;
      for (final open in ['(', '{{', '</', '!', '~', r'\', '^']) {
        expect(hasOnlySigns(open), isTrue, reason: open);
      }
      for (final open in [
        'a',
        '(a',
        'a(',
        '1',
        '_',
        '( ',
        ' ',
        '\t',
        'é',
        '«',
      ]) {
        expect(hasOnlySigns(open), isFalse, reason: '"$open"');
      }
    });

    test('with the same result as with it', () {
      final tokens = _create(const [
        (open: '{', close: '}'),
        (open: '{{', close: '}}'),
        (open: '</', close: '/>'),
        (open: '<', close: '>'),
      ]);
      const units = ['{', '}', '<', '/', '>', '\n', 'a', 'é', '😀'];
      var texts = [''];
      for (var length = 1; length <= 4; length++) {
        texts = [
          for (final text in texts)
            for (final unit in units) text + unit,
        ];
        for (final text in texts) {
          expect(
            [
              for (var i = 0; i < text.length; i++)
                tokens.getTokenAt(text, i, text.length),
            ],
            [
              for (var i = 0; i < text.length; i++)
                switch (tokens.regExp!.matchAsPrefix(text, i)) {
                  final match? => tokens.getToken(match[0]!),
                  null => null,
                },
            ],
            reason: text,
          );
        }
      }
    });

    test('and none at the characters behind ASCII', () {
      final tokens = _create(const [(open: '~', close: '}')]);
      const text = '~\x7f\x80\x81\uffff';
      expect(
        [
          for (var i = 0; i < text.length; i++)
            tokens.getTokenAt(text, i, text.length) != null,
        ],
        [true, false, false, false, false],
      );
    });

    test('up to the end that it is given', () {
      final tokens = _create(const [
        (open: '{', close: '}'),
        (open: '{{', close: '}}'),
        (open: '</', close: '/>'),
      ]);
      expect(tokens.getTokenAt('{{', 0, 2), same(tokens.getToken('{{')));
      expect(tokens.getTokenAt('{{', 0, 1), same(tokens.getToken('{')));
      expect(tokens.getTokenAt('</', 0, 1), isNull);
    });

    test('in a whole text', () {
      final tokens = _create(const [
        (open: '{', close: '}'),
        (open: '{{', close: '}}'),
      ]);
      final tokenizer = FastTokenizer('a{{{\n}b}}', tokens);
      expect(
        [
          for (Token? token; (token = tokenizer.read()) != null;)
            switch (token!) {
              BracketToken(:final astNode) => astNode.text,
              TextToken(:final length) =>
                '${length.lineCount},${length.columnCount}',
            },
        ],
        ['0,1', '{{', '{', '1,0', '}', '0,1', '}}'],
      );
    });
  });
}
