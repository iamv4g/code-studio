// Upstream: src/vs/base/test/common/filters.test.ts
import 'package:donaco/src/base/common/filters.dart';
import 'package:test/test.dart';

typedef _Filter = FuzzyMatch? Function(
  FuzzyPattern pattern,
  String word,
  String wordLow,
  int wordStart,
);

void main() {
  FuzzyMatch? fuzzyScore(
    FuzzyPattern pattern,
    String word,
    String low,
    int at,
  ) => pattern.matchIn(word, low, wordStart: at);
  FuzzyMatch? fuzzyScoreGracefulAggressive(
    FuzzyPattern pattern,
    String word,
    String low,
    int at,
  ) => pattern.gracefulMatchIn(word, low, wordStart: at);
  // Upstream's own, which the editor does not use.
  FuzzyMatch? fuzzyScoreGraceful(
    FuzzyPattern pattern,
    String word,
    String low,
    int at,
  ) =>
      fuzzyScore(pattern, word, low, at) ??
      fuzzyScoreGracefulAggressive(pattern, word, low, at);
  FuzzyMatch? anyScore(FuzzyPattern pattern, String word, String low, int at) =>
      pattern.anyMatchIn(word, low, wordStart: at);

  void assertMatches(
    String pattern,
    String word,
    String? decoratedWord,
    _Filter filter, {
    int patternPos = 0,
    int wordPos = 0,
    bool firstMatchCanBeWeak = false,
  }) {
    final match = filter(
      FuzzyPattern(
        pattern,
        start: patternPos,
        firstMatchCanBeWeak: firstMatchCanBeWeak,
      ),
      word,
      word.toLowerCase(),
      wordPos,
    );
    final actualWord = StringBuffer();
    var pos = 0;
    for (final (:start, :end)
        in match?.ranges ?? const <({int start, int end})>[]) {
      actualWord
        ..write(word.substring(pos, start))
        ..write('^${word.substring(start, end).split('').join('^')}');
      pos = end;
    }
    actualWord.write(word.substring(pos));
    expect(match == null ? null : '$actualWord', decoratedWord);
  }

  void assertTopScore(
    _Filter filter,
    String pattern,
    int expected,
    List<String> words,
  ) {
    var topScore = -(100 * 10);
    var topIdx = 0;
    for (final (i, word) in words.indexed) {
      final match = filter(FuzzyPattern(pattern), word, word.toLowerCase(), 0);
      if (match != null && match.score > topScore) {
        topScore = match.score;
        topIdx = i;
      }
    }
    expect(
      topIdx,
      expected,
      reason:
          '$pattern -> actual=${words[topIdx]} <> expected=${words[expected]}',
    );
  }

  test('fuzzyScore, #23215', () {
    assertMatches('tit', 'win.tit', 'win.^t^i^t', fuzzyScore);
    assertMatches('title', 'win.title', 'win.^t^i^t^l^e', fuzzyScore);
    assertMatches(
      'WordCla',
      'WordCharacterClassifier',
      '^W^o^r^dCharacter^C^l^assifier',
      fuzzyScore,
    );
    assertMatches(
      'WordCCla',
      'WordCharacterClassifier',
      '^W^o^r^d^Character^C^l^assifier',
      fuzzyScore,
    );
  });

  test('fuzzyScore, #23332', () {
    assertMatches('dete', '"editor.quickSuggestionsDelay"', null, fuzzyScore);
  });

  test('fuzzyScore, #23190', () {
    assertMatches(
      'c:\\do',
      '& \'C:\\Documents and Settings\'',
      '& \'^C^:^\\^D^ocuments and Settings\'',
      fuzzyScore,
    );
    assertMatches(
      'c:\\do',
      '& \'c:\\Documents and Settings\'',
      '& \'^c^:^\\^D^ocuments and Settings\'',
      fuzzyScore,
    );
  });

  test('fuzzyScore, #23581', () {
    assertMatches(
      'close',
      'css.lint.importStatement',
      '^css.^lint.imp^ort^Stat^ement',
      fuzzyScore,
    );
    assertMatches(
      'close',
      'css.colorDecorators.enable',
      '^css.co^l^orDecorator^s.^enable',
      fuzzyScore,
    );
    assertMatches(
      'close',
      'workbench.quickOpen.closeOnFocusOut',
      'workbench.quickOpen.^c^l^o^s^eOnFocusOut',
      fuzzyScore,
    );
    assertTopScore(fuzzyScore, 'close', 2, [
      'css.lint.importStatement',
      'css.colorDecorators.enable',
      'workbench.quickOpen.closeOnFocusOut',
    ]);
  });

  test('fuzzyScore, #23458', () {
    assertMatches(
      'highlight',
      'editorHoverHighlight',
      'editorHover^H^i^g^h^l^i^g^h^t',
      fuzzyScore,
    );
    assertMatches(
      'hhighlight',
      'editorHoverHighlight',
      'editor^Hover^H^i^g^h^l^i^g^h^t',
      fuzzyScore,
    );
    assertMatches('dhhighlight', 'editorHoverHighlight', null, fuzzyScore);
  });
  test('fuzzyScore, #23746', () {
    assertMatches('-moz', '-moz-foo', '^-^m^o^z-foo', fuzzyScore);
    assertMatches('moz', '-moz-foo', '-^m^o^z-foo', fuzzyScore);
    assertMatches('moz', '-moz-animation', '-^m^o^z-animation', fuzzyScore);
    assertMatches('moza', '-moz-animation', '-^m^o^z-^animation', fuzzyScore);
  });

  test('fuzzyScore', () {
    assertMatches('ab', 'abA', '^a^bA', fuzzyScore);
    assertMatches('ccm', 'cacmelCase', '^ca^c^melCase', fuzzyScore);
    assertMatches('bti', 'the_black_knight', null, fuzzyScore);
    assertMatches('ccm', 'camelCase', null, fuzzyScore);
    assertMatches('cmcm', 'camelCase', null, fuzzyScore);
    assertMatches('BK', 'the_black_knight', 'the_^black_^knight', fuzzyScore);
    assertMatches('KeyboardLayout=', 'KeyboardLayout', null, fuzzyScore);
    assertMatches(
      'LLL',
      'SVisualLoggerLogsList',
      'SVisual^Logger^Logs^List',
      fuzzyScore,
    );
    assertMatches('LLLL', 'SVilLoLosLi', null, fuzzyScore);
    assertMatches('LLLL', 'SVisualLoggerLogsList', null, fuzzyScore);
    assertMatches('TEdit', 'TextEdit', '^Text^E^d^i^t', fuzzyScore);
    assertMatches('TEdit', 'TextEditor', '^Text^E^d^i^tor', fuzzyScore);
    assertMatches('TEdit', 'Textedit', '^Text^e^d^i^t', fuzzyScore);
    assertMatches('TEdit', 'text_edit', '^text_^e^d^i^t', fuzzyScore);
    assertMatches(
      'TEditDit',
      'TextEditorDecorationType',
      '^Text^E^d^i^tor^Decorat^ion^Type',
      fuzzyScore,
    );
    assertMatches(
      'TEdit',
      'TextEditorDecorationType',
      '^Text^E^d^i^torDecorationType',
      fuzzyScore,
    );
    assertMatches('Tedit', 'TextEdit', '^Text^E^d^i^t', fuzzyScore);
    assertMatches('ba', '?AB?', null, fuzzyScore);
    assertMatches('bkn', 'the_black_knight', 'the_^black_^k^night', fuzzyScore);
    assertMatches('bt', 'the_black_knight', 'the_^black_knigh^t', fuzzyScore);
    assertMatches('ccm', 'camelCasecm', '^camel^Casec^m', fuzzyScore);
    assertMatches('fdm', 'findModel', '^fin^d^Model', fuzzyScore);
    assertMatches('fob', 'foobar', '^f^oo^bar', fuzzyScore);
    assertMatches('fobz', 'foobar', null, fuzzyScore);
    assertMatches('foobar', 'foobar', '^f^o^o^b^a^r', fuzzyScore);
    assertMatches(
      'form',
      'editor.formatOnSave',
      'editor.^f^o^r^matOnSave',
      fuzzyScore,
    );
    assertMatches('g p', 'Git: Pull', '^Git:^ ^Pull', fuzzyScore);
    assertMatches('g p', 'Git: Pull', '^Git:^ ^Pull', fuzzyScore);
    assertMatches('gip', 'Git: Pull', '^G^it: ^Pull', fuzzyScore);
    assertMatches('gip', 'Git: Pull', '^G^it: ^Pull', fuzzyScore);
    assertMatches('gp', 'Git: Pull', '^Git: ^Pull', fuzzyScore);
    assertMatches('gp', 'Git_Git_Pull', '^Git_Git_^Pull', fuzzyScore);
    assertMatches('is', 'ImportStatement', '^Import^Statement', fuzzyScore);
    assertMatches('is', 'isValid', '^i^sValid', fuzzyScore);
    assertMatches('lowrd', 'lowWord', '^l^o^wWo^r^d', fuzzyScore);
    assertMatches('myvable', 'myvariable', '^m^y^v^aria^b^l^e', fuzzyScore);
    assertMatches('no', '', null, fuzzyScore);
    assertMatches('no', 'match', null, fuzzyScore);
    assertMatches('ob', 'foobar', null, fuzzyScore);
    assertMatches(
      'sl',
      'SVisualLoggerLogsList',
      '^SVisual^LoggerLogsList',
      fuzzyScore,
    );
    assertMatches(
      'sllll',
      'SVisualLoggerLogsList',
      '^SVisua^l^Logger^Logs^List',
      fuzzyScore,
    );
    assertMatches('Three', 'HTMLHRElement', null, fuzzyScore);
    assertMatches('Three', 'Three', '^T^h^r^e^e', fuzzyScore);
    assertMatches('fo', 'barfoo', null, fuzzyScore);
    assertMatches('fo', 'bar_foo', 'bar_^f^oo', fuzzyScore);
    assertMatches('fo', 'bar_Foo', 'bar_^F^oo', fuzzyScore);
    assertMatches('fo', 'bar foo', 'bar ^f^oo', fuzzyScore);
    assertMatches('fo', 'bar.foo', 'bar.^f^oo', fuzzyScore);
    assertMatches('fo', 'bar/foo', 'bar/^f^oo', fuzzyScore);
    assertMatches('fo', 'bar\\foo', 'bar\\^f^oo', fuzzyScore);
  });

  test('fuzzyScore (first match can be weak)', () {
    assertMatches(
      'Three',
      'HTMLHRElement',
      'H^TML^H^R^El^ement',
      fuzzyScore,
      firstMatchCanBeWeak: true,
    );
    assertMatches(
      'tor',
      'constructor',
      'construc^t^o^r',
      fuzzyScore,
      firstMatchCanBeWeak: true,
    );
    assertMatches(
      'ur',
      'constructor',
      'constr^ucto^r',
      fuzzyScore,
      firstMatchCanBeWeak: true,
    );
    assertTopScore(fuzzyScore, 'tor', 2, ['constructor', 'Thor', 'cTor']);
  });

  test('fuzzyScore, many matches', () {
    assertMatches(
      'aaaaaa',
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      '^a^a^a^a^a^aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      fuzzyScore,
    );
  });

  test('Freeze when fjfj -> jfjf, https://github.com/microsoft/vscode/issues/91807', () {
    assertMatches('jfjfj', 'fjfjfjfjfjfjfjfjfjfjfj', null, fuzzyScore);
    assertMatches(
      'jfjfjfjfjfjfjfjfjfj',
      'fjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfj',
      null,
      fuzzyScore,
    );
    assertMatches(
      'jfjfjfjfjfjfjfjfjfjjfjfjfjfjfjfjfjfjfjjfjfjfjfjfjfjfjfjfjjfjfjfjfjfjfjfjfjfjjfjfjfjfjfjfjfjfjfjjfjfjfjfjfjfjfjfjfj',
      'fjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfj',
      null,
      fuzzyScore,
    );
    assertMatches(
      'jfjfjfjfjfjfjfjfjfj',
      'fJfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfj',
      'f^J^f^j^f^j^f^j^f^j^f^j^f^j^f^j^f^j^f^jfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfj', // strong match
      fuzzyScore,
    );
    assertMatches(
      'jfjfjfjfjfjfjfjfjfj',
      'fjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfj',
      'f^j^f^j^f^j^f^j^f^j^f^j^f^j^f^j^f^j^f^jfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfj', // any match
      fuzzyScore,
      firstMatchCanBeWeak: true,
    );
  });

  test('fuzzyScore, issue #26423', () {
    assertMatches('baba', 'abababab', null, fuzzyScore);

    assertMatches(
      'fsfsfs',
      'dsafdsafdsafdsafdsafdsafdsafasdfdsa',
      null,
      fuzzyScore,
    );
    assertMatches(
      'fsfsfsfsfsfsfsf',
      'dsafdsafdsafdsafdsafdsafdsafasdfdsafdsafdsafdsafdsfdsafdsfdfdfasdnfdsajfndsjnafjndsajlknfdsa',
      null,
      fuzzyScore,
    );
  });

  test('Fuzzy IntelliSense matching vs Haxe metadata completion, #26995', () {
    assertMatches('f', ':Foo', ':^Foo', fuzzyScore);
    assertMatches('f', ':foo', ':^foo', fuzzyScore);
  });

  test('Separator only match should not be weak #79558', () {
    assertMatches('.', 'foo.bar', 'foo^.bar', fuzzyScore);
  });

  test("Cannot set property '1' of undefined, #26511", () {
    final word = 'a' * 122;
    final pattern = 'a' * 119;
    expect(
      FuzzyPattern(pattern).matchIn(word, word),
      isNotNull,
    ); // must not explode
  });

  test('Vscode 1.12 no longer obeys \'sortText\' in completion items (from language server), #26096', () {
    assertMatches('  ', '  group', null, fuzzyScore, patternPos: 2);
    assertMatches('  g', '  group', '  ^group', fuzzyScore, patternPos: 2);
    assertMatches('g', '  group', '  ^group', fuzzyScore);
    assertMatches('g g', '  groupGroup', null, fuzzyScore);
    assertMatches('g g', '  group Group', '  ^group^ ^Group', fuzzyScore);
    assertMatches(
      ' g g',
      '  group Group',
      '  ^group^ ^Group',
      fuzzyScore,
      patternPos: 1,
    );
    assertMatches('zz', 'zzGroup', '^z^zGroup', fuzzyScore);
    assertMatches('zzg', 'zzGroup', '^z^z^Group', fuzzyScore);
    assertMatches('g', 'zzGroup', 'zz^Group', fuzzyScore);
  });

  test('patternPos isn\'t working correctly #79815', () {
    assertMatches(
      ':p'.substring(1),
      'prop',
      '^prop',
      fuzzyScore,
      patternPos: 0,
    );
    assertMatches(':p', 'prop', '^prop', fuzzyScore, patternPos: 1);
    assertMatches(':p', 'prop', null, fuzzyScore, patternPos: 2);
    assertMatches(':p', 'proP', 'pro^P', fuzzyScore, patternPos: 1, wordPos: 1);
    assertMatches(
      ':p',
      'aprop',
      'a^prop',
      fuzzyScore,
      patternPos: 1,
      firstMatchCanBeWeak: true,
    );
    assertMatches(
      ':p',
      'aprop',
      null,
      fuzzyScore,
      patternPos: 1,
      firstMatchCanBeWeak: false,
    );
  });

  test('topScore - fuzzyScore', () {
    assertTopScore(fuzzyScore, 'cons', 2, [
      'ArrayBufferConstructor',
      'Console',
      'console',
    ]);
    assertTopScore(fuzzyScore, 'Foo', 1, ['foo', 'Foo', 'foo']);

    // #24904
    assertTopScore(fuzzyScore, 'onMess', 1, [
      'onmessage',
      'onMessage',
      'onThisMegaEscape',
    ]);

    assertTopScore(fuzzyScore, 'CC', 1, ['camelCase', 'CamelCase']);
    assertTopScore(fuzzyScore, 'cC', 0, ['camelCase', 'CamelCase']);
    // assertTopScore(fuzzyScore, 'cC', 1, ['ccfoo', 'camelCase']);
    // assertTopScore(fuzzyScore, 'cC', 1, ['ccfoo', 'camelCase', 'foo-cC-bar']);

    // issue #17836
    // assertTopScore(fuzzyScore, 'TEdit', 1, ['TextEditorDecorationType', 'TextEdit', 'TextEditor']);
    assertTopScore(fuzzyScore, 'p', 4, [
      'parse',
      'posix',
      'pafdsa',
      'path',
      'p',
    ]);
    assertTopScore(fuzzyScore, 'pa', 0, ['parse', 'pafdsa', 'path']);

    // issue #14583
    assertTopScore(fuzzyScore, 'log', 3, [
      'HTMLOptGroupElement',
      'ScrollLogicalPosition',
      'SVGFEMorphologyElement',
      'log',
      'logger',
    ]);
    assertTopScore(fuzzyScore, 'e', 2, [
      'AbstractWorker',
      'ActiveXObject',
      'else',
    ]);

    // issue #14446
    assertTopScore(fuzzyScore, 'workbench.sideb', 1, [
      'workbench.editor.defaultSideBySideLayout',
      'workbench.sideBar.location',
    ]);

    // issue #11423
    assertTopScore(fuzzyScore, 'editor.r', 2, [
      'diffEditor.renderSideBySide',
      'editor.overviewRulerlanes',
      'editor.renderControlCharacter',
      'editor.renderWhitespace',
    ]);
    // assertTopScore(fuzzyScore, 'editor.R', 1, ['diffEditor.renderSideBySide', 'editor.overviewRulerlanes', 'editor.renderControlCharacter', 'editor.renderWhitespace']);
    // assertTopScore(fuzzyScore, 'Editor.r', 0, ['diffEditor.renderSideBySide', 'editor.overviewRulerlanes', 'editor.renderControlCharacter', 'editor.renderWhitespace']);

    assertTopScore(fuzzyScore, '-mo', 1, ['-ms-ime-mode', '-moz-columns']);
    // dupe, issue #14861
    assertTopScore(fuzzyScore, 'convertModelPosition', 0, [
      'convertModelPositionToViewPosition',
      'convertViewToModelPosition',
    ]);
    // dupe, issue #14942
    assertTopScore(fuzzyScore, 'is', 0, [
      'isValidViewletId',
      'import statement',
    ]);

    assertTopScore(fuzzyScore, 'title', 1, [
      'files.trimTrailingWhitespace',
      'window.title',
    ]);

    assertTopScore(fuzzyScore, 'const', 1, [
      'constructor',
      'const',
      'cuOnstrul',
    ]);
  });

  test('Unexpected suggestion scoring, #28791', () {
    assertTopScore(fuzzyScore, '_lines', 1, ['_lineStarts', '_lines']);
    assertTopScore(fuzzyScore, '_lines', 1, ['_lineS', '_lines']);
    assertTopScore(fuzzyScore, '_lineS', 0, ['_lineS', '_lines']);
  });

  test('Bad completion ranking changes valid variable name to class name when pressing "." #187055', () {
    assertTopScore(fuzzyScore, 'a', 1, ['A', 'a']);
    assertTopScore(fuzzyScore, 'theme', 1, ['Theme', 'theme']);
  }, skip: 'Upstream skips it too');

  test('HTML closing tag proposal filtered out #38880', () {
    assertMatches(
      '\t\t<',
      '\t\t</body>',
      '^\t^\t^</body>',
      fuzzyScore,
      patternPos: 0,
    );
    assertMatches(
      '\t\t<',
      '\t\t</body>',
      '\t\t^</body>',
      fuzzyScore,
      patternPos: 2,
    );
    assertMatches('\t<', '\t</body>', '\t^</body>', fuzzyScore, patternPos: 1);
  });

  test('fuzzyScoreGraceful', () {
    assertMatches('rlut', 'result', null, fuzzyScore);
    assertMatches('rlut', 'result', '^res^u^l^t', fuzzyScoreGraceful);

    assertMatches('cno', 'console', '^co^ns^ole', fuzzyScore);
    assertMatches('cno', 'console', '^co^ns^ole', fuzzyScoreGraceful);
    assertMatches('cno', 'console', '^c^o^nsole', fuzzyScoreGracefulAggressive);
    assertMatches('cno', 'co_new', '^c^o_^new', fuzzyScoreGraceful);
    assertMatches('cno', 'co_new', '^c^o_^new', fuzzyScoreGracefulAggressive);
  });

  test('List highlight filter: Not all characters from match are highlighterd #66923', () {
    assertMatches(
      'foo',
      'barbarbarbarbarbarbarbarbarbarbarbarbarbarbarbar_foo',
      'barbarbarbarbarbarbarbarbarbarbarbarbarbarbarbar_^f^o^o',
      fuzzyScore,
    );
  });

  test('Autocompletion is matched against truncated filterText to 54 characters #74133', () {
    assertMatches(
      'foo',
      'ffffffffffffffffffffffffffffbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbar_foo',
      'ffffffffffffffffffffffffffffbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbar_^f^o^o',
      fuzzyScore,
    );
    assertMatches(
      'Aoo',
      'Affffffffffffffffffffffffffffbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbar_foo',
      '^Affffffffffffffffffffffffffffbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbar_f^o^o',
      fuzzyScore,
    );
    assertMatches(
      'foo',
      'Gffffffffffffffffffffffffffffbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbar_foo',
      null,
      fuzzyScore,
    );
  });

  test('"Go to Symbol" with the exact method name doesn\'t work as expected #84787', () {
    final pattern = FuzzyPattern(':get', start: 1, firstMatchCanBeWeak: true);
    expect(pattern.scoreOf('get', 'get'), isNotNull);
  });

  test('Wrong highlight after emoji #113404', () {
    assertMatches(
      'di',
      '✨div classname=""></div>',
      '✨^d^iv classname=""></div>',
      fuzzyScore,
    );
    assertMatches(
      'di',
      'adiv classname=""></div>',
      'adiv classname=""></^d^iv>',
      fuzzyScore,
    );
  });

  test('Suggestion is not highlighted #85826', () {
    assertMatches(
      'SemanticTokens',
      'SemanticTokensEdits',
      '^S^e^m^a^n^t^i^c^T^o^k^e^n^sEdits',
      fuzzyScore,
    );
    assertMatches(
      'SemanticTokens',
      'SemanticTokensEdits',
      '^S^e^m^a^n^t^i^c^T^o^k^e^n^sEdits',
      fuzzyScoreGracefulAggressive,
    );
  });

  test('IntelliSense completion not correctly highlighting text in front of cursor #115250', () {
    assertMatches('lo', 'log', '^l^og', fuzzyScore);
    assertMatches('.lo', 'log', '^l^og', anyScore);
    assertMatches('.', 'log', 'log', anyScore);
  });

  test('anyScore should not require a strong first match', () {
    assertMatches('bar', 'foobAr', 'foo^b^A^r', anyScore);
    assertMatches('bar', 'foobar', 'foo^b^a^r', anyScore);
  });

  test(
    'the first character begins a part of the word, if nobody says else',
    () {
      expect(FuzzyPattern('u').scoreOf('foobuz', 'foobuz'), isNull);
      expect(
        FuzzyPattern(
          'u',
          firstMatchCanBeWeak: true,
        ).scoreOf('foobuz', 'foobuz'),
        isNotNull,
      );
    },
  );

  test('a word may have the same character everywhere', () {
    final word = 'a' * FuzzyPattern.maxLength;
    for (final typed in ['a', 'aa', word]) {
      final pattern = FuzzyPattern(typed);
      expect(pattern.scoreOf(word, word), pattern.matchIn(word, word)!.score);
    }
  });

  test('the whole word is looked at if nobody says where to begin', () {
    final pattern = FuzzyPattern('a', firstMatchCanBeWeak: false);
    expect(pattern.scoreOf('ab', 'ab'), isNotNull);
    expect(pattern.scoreOf('ab', 'ab', wordStart: 1), isNull);
    expect(pattern.gracefulScoreOf('ab', 'ab'), isNotNull);
    expect(pattern.matchIn('ab', 'ab')?.positions, [0]);
    expect(pattern.gracefulMatchIn('ab', 'ab')?.positions, [0]);
    expect(pattern.anyMatchIn('ab', 'ab').positions, [0]);
  });

  test('configurable full match boost', () {
    const a = 'createModelServices';
    const b = 'create';
    int score(String word, {required bool boost, int wordStart = 0}) =>
        FuzzyPattern(
          'create',
          firstMatchCanBeWeak: true,
          boostFullMatch: boost,
        ).scoreOf(word, word.toLowerCase(), wordStart: wordStart)!;

    expect(score(a, boost: true), lessThan(score(b, boost: true)));

    // also works with wordStart > 0 (https://github.com/microsoft/vscode/issues/187921)
    const wordPrefix = r'$(symbol-function) ';
    expect(
      score('$wordPrefix$a', boost: true, wordStart: wordPrefix.length),
      lessThan(
        score('$wordPrefix$b', boost: true, wordStart: wordPrefix.length),
      ),
    );

    expect(score(a, boost: false), score(b, boost: false));
  });

  test('Unexpected suggest highlighting ignores whole word match in favor of matching first letter#147423', () {
    assertMatches('i', 'machine/{id}', 'machine/{^id}', fuzzyScore);
    assertMatches('ok', 'obobobf{ok}/user', '^obobobf{o^k}/user', fuzzyScore);
  });
}
