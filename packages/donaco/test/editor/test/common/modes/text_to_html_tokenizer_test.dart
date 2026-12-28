// Upstream: src/vs/editor/test/common/modes/textToHtmlTokenizer.test.ts
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/null_tokenize.dart';
import 'package:donaco/src/editor/common/languages/text_to_html_tokenizer.dart';
import 'package:donaco/src/editor/common/services/language_service.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../comment_tokenizer.dart';
import '../core/test_language_id_codec.dart';
import '../core/test_line_token.dart';
import '../test_tokenization_support.dart';

/// One token up to [end] with the color [foreground].
TestLineToken _token(int end, int foreground, [FontStyle style = .none]) =>
    TestLineToken(
      end,
      TokenMetadata(
        foreground << kForegroundOffset | style.value << kFontStyleOffset,
      ),
    );

/// Dots have the color 7 and all else 9.
final _support = TestTokenizationSupport((line, state) {
  final tokens = <int>[];
  int? previous;
  for (var i = 0; i < line.length; i++) {
    final color = line[i] == '.' ? 7 : 9;
    if (color != previous) {
      tokens.addAll([i, color << kForegroundOffset]);
    }
    previous = color;
  }
  return (tokens: tokens, endState: state);
});

const _kColorMap = [
  'none',
  '#000000',
  '#ffffff',
  '#ff0000',
  '#00ff00',
  '#0000ff',
];

void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  String html(
    String text,
    List<TestLineToken> tokens,
    int startOffset,
    int endOffset, {
    bool useNbsp = true,
  }) {
    final result = StringBuffer();
    ColoredLineWriter(
      result,
      colorMap: _kColorMap,
      tabSize: 4,
      useNbsp: useNbsp,
    ).write(
      text,
      TestLineTokens(tokens),
      startOffset: startOffset,
      endOffset: endOffset,
    );
    return '$result';
  }

  group('Editor Modes - textToHtmlTokenizer', () {
    const line =
        '<span class="mtk7">.</span>'
        '<span class="mtk9">abc</span>'
        '<span class="mtk7">..</span>'
        '<span class="mtk9">def</span>'
        '<span class="mtk7">...</span>'
        '<span class="mtk9">gh</span>';

    test('TextToHtmlTokenizer 1', () {
      expect(
        tokenizeWith(_support, '.abc..def...gh', TestLanguageIdCodec()),
        '<div class="monaco-tokenized-source">$line</div>',
      );
    });

    test('TextToHtmlTokenizer 2', () {
      expect(
        tokenizeWith(
          _support,
          '.abc..def...gh\n.abc..def...gh',
          TestLanguageIdCodec(),
        ),
        '<div class="monaco-tokenized-source">$line<br/>$line</div>',
      );
    });

    test('tokenizeLineToHTML', () {
      const text = 'Ciao hello world!';
      final tokens = [
        _token(4, 3, FontStyle.bold | .italic),
        _token(5, 1),
        _token(10, 4),
        _token(11, 1),
        _token(17, 5, .underline),
      ];
      const ciao =
          '<span style="color: #ff0000;font-style: italic;font-weight: bold;">';
      const space = '<span style="color: #000000;"> </span>';
      const hello = '<span style="color: #00ff00;">hello</span>';
      const world = '<span style="color: #0000ff;text-decoration: underline;">';
      for (final (start, end, expected) in [
        (0, 17, '${ciao}Ciao</span>$space$hello$space${world}world!</span>'),
        (0, 12, '${ciao}Ciao</span>$space$hello$space${world}w</span>'),
        (0, 11, '${ciao}Ciao</span>$space$hello$space'),
        (1, 11, '${ciao}iao</span>$space$hello$space'),
        (4, 11, '<span style="color: #000000;">&#160;</span>$hello$space'),
        (5, 11, '$hello$space'),
        (5, 10, hello),
        (6, 9, '<span style="color: #00ff00;">ell</span>'),
      ]) {
        expect(html(text, tokens, start, end), '<div>$expected</div>');
      }
    });

    test('tokenizeLineToHTML handle spaces #35954', () {
      const text = '  Ciao   hello world!';
      final tokens = [
        _token(2, 1),
        _token(6, 3, FontStyle.bold | .italic),
        _token(9, 1),
        _token(14, 4),
        _token(15, 1),
        _token(21, 5, .underline),
      ];
      const begin =
          '<div><span style="color: #000000;">&#160; </span>'
          '<span style="color: #ff0000;font-style: italic;font-weight: bold;">';
      const middle =
          'Ciao</span><span style="color: #000000;"> &#160; </span>'
          '<span style="color: #00ff00;">hello</span>'
          '<span style="color: #000000;"> </span>'
          '<span style="color: #0000ff;text-decoration: underline;">';
      expect(html(text, tokens, 0, 21), '$begin${middle}world!</span></div>');
      expect(html(text, tokens, 0, 17), '$begin${middle}wo</span></div>');
      expect(html(text, tokens, 0, 3), '${begin}C</span></div>');
    });

    // The second tab begins at column 5 and is 3 spaces wide, also when what is
    // before it is not copied.
    test('tokenizeLineToHTML with tabs and non-zero startOffset #263387', () {
      const text = '\ta\tb';
      final tokens = [_token(1, 1), _token(2, 3), _token(3, 1), _token(4, 4)];
      expect(
        html(text, tokens, 0, 4),
        '<div>'
        '<span style="color: #000000;">&#160; &#160; </span>'
        '<span style="color: #ff0000;">a</span>'
        '<span style="color: #000000;"> &#160; </span>'
        '<span style="color: #00ff00;">b</span>'
        '</div>',
      );
      expect(
        html(text, tokens, 2, 4),
        '<div>'
        '<span style="color: #000000;">&#160; &#160;</span>'
        '<span style="color: #00ff00;">b</span>'
        '</div>',
      );
    });
  });

  group('not in upstream', () {
    String plain(String text, {int start = 0, bool useNbsp = false}) {
      final result = html(
        text,
        [_token(text.length, 1)],
        start,
        text.length,
        useNbsp: useNbsp,
      );
      const begin = '<div><span style="color: #000000;">';
      const end = '</span></div>';
      expect(result, allOf(startsWith(begin), endsWith(end)));
      return result.substring(begin.length, result.length - end.length);
    }

    test('nothing of the text becomes a tag', () {
      expect(plain('a<b>&amp;"\u0000'), 'a&lt;b&gt;&amp;amp;"&#00;');
      expect(
        tokenizeWith(null, '<b>&\r\n', TestLanguageIdCodec()),
        '<div class="monaco-tokenized-source">'
        '<span class="mtk1">&lt;b&gt;&amp;</span><br/>'
        '<span class="mtk1"></span></div>',
      );
    });

    test('a sign that breaks the line is replaced', () {
      expect(
        plain('a\u2028b\u2029c\u0085d\ufeffe'),
        'a\ufffdb\ufffdc\ufffdd\ufffde',
      );
      // The digits do not become a part of the space.
      expect(plain('a\r12'), 'a&#8203;12');
    });

    test('spaces stay as they are without useNbsp', () {
      expect(plain('  a  b\tc'), '  a  b  c');
      expect(plain('  a  b\tc', useNbsp: true), '&#160; a &#160;b &#160;c');
    });

    test('a wide sign takes two columns', () {
      expect(plain('漢\tb'), '漢  b');
      expect(plain('漢\tb', start: 1), '  b');
      expect(plain('😀ab'), '😀ab');
    });

    test('a color that the theme does not have is left out', () {
      expect(
        html('ab', [_token(1, 9, .bold), _token(2, 1)], 0, 2),
        '<div><span style="font-weight: bold;">a</span>'
        '<span style="color: #000000;">b</span></div>',
      );
    });

    test('tokens that are older than the text', () {
      expect(
        html('ab', [_token(1, 1), _token(4, 3)], 0, 4),
        '<div><span style="color: #000000;">a</span>'
        '<span style="color: #ff0000;">b</span></div>',
      );
    });

    test('waits for the tokenizer of a language', () async {
      final service = LanguageService();
      addTearDown(service.dispose);
      const id = 'textToHtmlTokenizerTest';
      const withoutTokens =
          '<div class="monaco-tokenized-source">'
          '<span class="mtk1">.a</span></div>';
      const withTokens =
          '<div class="monaco-tokenized-source"><span class="mtk7">.</span>'
          '<span class="mtk9">a</span></div>';

      expect(await tokenizeToString(service, '.a', null), withoutTokens);
      expect(await tokenizeToString(service, '.a', id), withoutTokens);

      final factory = tokenizationRegistry.registerFactory(id, _Lazy());
      addTearDown(factory.dispose);
      expect(tokenizeToStringSync(service, '.a', id), withoutTokens);
      expect(await tokenizeToString(service, '.a', id), withTokens);
      expect(tokenizeToStringSync(service, '.a', id), withTokens);
    });

    test('the state goes from line to line', () {
      final states = <IState>[];
      const end = _State();
      tokenizeWith(
        TestTokenizationSupport((line, state) {
          states.add(state);
          return (tokens: [0, 1], endState: end);
        }),
        'a\nb',
        TestLanguageIdCodec(),
      );
      expect(states, [same(kNullState), same(end)]);
    });

    test('every line has an end for the tokenizer, also the last one', () {
      final tokenizer = CommentTokenizer();
      tokenizeWith(tokenizer, 'a\nb', TestLanguageIdCodec());
      expect(tokenizer.lines, ['a', 'b']);
    });
  });
}

class _Lazy implements ILazyTokenizationSupport<ITokenizationSupport> {
  @override
  Future<ITokenizationSupport?> get tokenizationSupport async => _support;
}

class const _State() implements IState {
  @override
  IState clone() => this;

  @override
  bool equals(IState other) => identical(this, other);
}
