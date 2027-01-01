// Upstream: src/vs/editor/contrib/find/test/browser/replacePattern.test.ts
import 'package:donaco/src/base/common/search.dart';
import 'package:donaco/src/editor/contrib/find/browser/replace_pattern.dart';
import 'package:test/test.dart';

void main() {
  void testParse(String input, List<ReplacePiece> pieces) =>
      expect(parseReplaceString(input), ReplacePattern(pieces), reason: input);

  void assertReplace(
    String target,
    RegExp search,
    String replaceString,
    String expected,
  ) {
    final match = search.firstMatch(target)!;
    expect(
      parseReplaceString(replaceString).buildReplaceString(
        match.groups([for (var i = 0; i <= match.groupCount; i++) i]),
      ),
      expected,
      reason: '$target.replace($search, $replaceString)',
    );
  }

  void assertCase(List<String> target, String replaceString, String expected) =>
      expect(
        buildReplaceStringWithCasePreserved(target.first, replaceString),
        expected,
      );

  void assertPreserved(
    List<String> target,
    String replaceString,
    String expected,
  ) => expect(
    parseReplaceString(replaceString)
        .buildReplaceString(target, preserveCase: true),
    expected,
  );

  test('parse replace string', () {
    // no backslash => no treatment
    testParse('hello', const [StaticPiece('hello')]);

    // \t => TAB
    testParse('\\thello', const [StaticPiece('\thello')]);
    testParse('h\\tello', const [StaticPiece('h\tello')]);
    testParse('hello\\t', const [StaticPiece('hello\t')]);

    // \n => LF
    testParse('\\nhello', const [StaticPiece('\nhello')]);

    // \\t => \t
    testParse('\\\\thello', const [StaticPiece('\\thello')]);
    testParse('h\\\\tello', const [StaticPiece('h\\tello')]);
    testParse('hello\\\\t', const [StaticPiece('hello\\t')]);

    // \\\t => \TAB
    testParse('\\\\\\thello', const [StaticPiece('\\\thello')]);

    // \\\\t => \\t
    testParse('\\\\\\\\thello', const [StaticPiece('\\\\thello')]);

    // \ at the end => no treatment
    testParse('hello\\', const [StaticPiece('hello\\')]);

    // \ with unknown char => no treatment
    testParse('hello\\x', const [StaticPiece('hello\\x')]);

    // \ with back reference => no treatment
    testParse('hello\\0', const [StaticPiece('hello\\0')]);

    testParse('hello\$&', const [StaticPiece('hello'), MatchPiece(0)]);
    testParse('hello\$0', const [StaticPiece('hello'), MatchPiece(0)]);
    testParse('hello\$02', const [
      StaticPiece('hello'),
      MatchPiece(0),
      StaticPiece('2'),
    ]);
    testParse('hello\$1', const [StaticPiece('hello'), MatchPiece(1)]);
    testParse('hello\$2', const [StaticPiece('hello'), MatchPiece(2)]);
    testParse('hello\$9', const [StaticPiece('hello'), MatchPiece(9)]);
    testParse('\$9hello', const [MatchPiece(9), StaticPiece('hello')]);

    testParse('hello\$12', const [StaticPiece('hello'), MatchPiece(12)]);
    testParse('hello\$99', const [StaticPiece('hello'), MatchPiece(99)]);
    testParse('hello\$99a', const [
      StaticPiece('hello'),
      MatchPiece(99),
      StaticPiece('a'),
    ]);
    testParse('hello\$1a', const [
      StaticPiece('hello'),
      MatchPiece(1),
      StaticPiece('a'),
    ]);
    testParse('hello\$100', const [
      StaticPiece('hello'),
      MatchPiece(10),
      StaticPiece('0'),
    ]);
    testParse('hello\$100a', const [
      StaticPiece('hello'),
      MatchPiece(10),
      StaticPiece('0a'),
    ]);
    testParse('hello\$10a0', const [
      StaticPiece('hello'),
      MatchPiece(10),
      StaticPiece('a0'),
    ]);
    testParse('hello\$\$', const [StaticPiece('hello\$')]);
    testParse('hello\$\$0', const [StaticPiece('hello\$0')]);

    testParse('hello\$`', const [StaticPiece('hello\$`')]);
    testParse('hello\$\'', const [StaticPiece('hello\$\'')]);
  });

  test('parse replace string with case modifiers', () {
    // \U, \u => uppercase  \L, \l => lowercase  \E => cancel

    testParse('hello\\U\$1', const [
      StaticPiece('hello'),
      MatchPiece(1, [.upperAll]),
    ]);
    assertReplace(
      'func privateFunc(',
      RegExp(r'func (\w+)\('),
      'func \\U\$1(',
      'func PRIVATEFUNC(',
    );

    testParse('hello\\u\$1', const [
      StaticPiece('hello'),
      MatchPiece(1, [.upper]),
    ]);
    assertReplace(
      'func privateFunc(',
      RegExp(r'func (\w+)\('),
      'func \\u\$1(',
      'func PrivateFunc(',
    );

    testParse('hello\\L\$1', const [
      StaticPiece('hello'),
      MatchPiece(1, [.lowerAll]),
    ]);
    assertReplace(
      'func privateFunc(',
      RegExp(r'func (\w+)\('),
      'func \\L\$1(',
      'func privatefunc(',
    );

    testParse('hello\\l\$1', const [
      StaticPiece('hello'),
      MatchPiece(1, [.lower]),
    ]);
    assertReplace(
      'func PrivateFunc(',
      RegExp(r'func (\w+)\('),
      'func \\l\$1(',
      'func privateFunc(',
    );

    testParse('hello\$1\\u\\u\\U\$4goodbye', const [
      StaticPiece('hello'),
      MatchPiece(1),
      MatchPiece(4, [.upper, .upper, .upperAll]),
      StaticPiece('goodbye'),
    ]);
    assertReplace(
      'hellogooDbye',
      RegExp(r'hello(\w+)'),
      'hello\\u\\u\\l\\l\\U\$1',
      'helloGOodBYE',
    );
  });

  test('replace has JavaScript semantics', () {
    assertReplace('hi', RegExp(r'hi'), 'hello', 'hello');
    assertReplace('hi', RegExp(r'hi'), '\\t', '\t');
    assertReplace('hi', RegExp(r'hi'), '\\n', '\n');
    assertReplace('hi', RegExp(r'hi'), '\\\\t', '\\t');
    assertReplace('hi', RegExp(r'hi'), '\\\\n', '\\n');

    // implicit capture group 0
    assertReplace('hi', RegExp(r'hi'), 'hello\$&', 'hellohi');
    assertReplace('hi', RegExp(r'hi'), 'hello\$0', 'hellohi');
    assertReplace('hi', RegExp(r'hi'), 'hello\$&1', 'hellohi1');
    assertReplace('hi', RegExp(r'hi'), 'hello\$01', 'hellohi1');

    // capture groups have funny semantics in replace strings
    // the replace string interprets $nn as a captured group only if it exists in the search regex
    assertReplace('hi', RegExp(r'(hi)'), 'hello\$10', 'hellohi0');
    assertReplace(
      'hi',
      RegExp(r'(hi)()()()()()()()()()'),
      'hello\$10',
      'hello',
    );
    assertReplace('hi', RegExp(r'(hi)'), 'hello\$100', 'hellohi00');
    assertReplace('hi', RegExp(r'(hi)'), 'hello\$20', 'hello\$20');
  });

  test('get replace string if given text is a complete match', () {
    assertReplace('bla', RegExp(r'bla'), 'hello', 'hello');
    assertReplace('bla', RegExp(r'(bla)'), 'hello', 'hello');
    assertReplace('bla', RegExp(r'(bla)'), 'hello\$0', 'hellobla');

    final searchRegex = RegExp(
      r'''let\s+(\w+)\s*=\s*require\s*\(\s*['"]([\w\.\-/]+)\s*['"]\s*\)\s*''',
    );
    assertReplace(
      'let fs = require(\'fs\')',
      searchRegex,
      'import * as \$1 from \'\$2\';',
      'import * as fs from \'fs\';',
    );
    assertReplace(
      'let something = require(\'fs\')',
      searchRegex,
      'import * as \$1 from \'\$2\';',
      'import * as something from \'fs\';',
    );
    assertReplace(
      'let something = require(\'fs\')',
      searchRegex,
      'import * as \$1 from \'\$1\';',
      'import * as something from \'something\';',
    );
    assertReplace(
      'let something = require(\'fs\')',
      searchRegex,
      'import * as \$2 from \'\$1\';',
      'import * as fs from \'something\';',
    );
    assertReplace(
      'let something = require(\'fs\')',
      searchRegex,
      'import * as \$0 from \'\$0\';',
      'import * as let something = require(\'fs\') from \'let something = require(\'fs\')\';',
    );
    assertReplace(
      'let fs = require(\'fs\')',
      searchRegex,
      'import * as \$1 from \'\$2\';',
      'import * as fs from \'fs\';',
    );
    assertReplace('for ()', RegExp(r'for(.*)'), 'cat\$1', 'cat ()');

    // issue #18111
    assertReplace(
      'HRESULT OnAmbientPropertyChange(DISPID   dispid);',
      RegExp(r'\b\s{3}\b'),
      ' ',
      ' ',
    );
  });

  test('get replace string if match is sub-string of the text', () {
    assertReplace('this is a bla text', RegExp(r'bla'), 'hello', 'hello');
    assertReplace(
      'this is a bla text',
      RegExp(r'this(?=.*bla)'),
      'that',
      'that',
    );
    assertReplace(
      'this is a bla text',
      RegExp(r'(th)is(?=.*bla)'),
      '\$1at',
      'that',
    );
    assertReplace(
      'this is a bla text',
      RegExp(r'(th)is(?=.*bla)'),
      '\$1e',
      'the',
    );
    assertReplace(
      'this is a bla text',
      RegExp(r'(th)is(?=.*bla)'),
      '\$1ere',
      'there',
    );
    assertReplace(
      'this is a bla text',
      RegExp(r'(th)is(?=.*bla)'),
      '\$1',
      'th',
    );
    assertReplace(
      'this is a bla text',
      RegExp(r'(th)is(?=.*bla)'),
      'ma\$1',
      'math',
    );
    assertReplace(
      'this is a bla text',
      RegExp(r'(th)is(?=.*bla)'),
      'ma\$1s',
      'maths',
    );
    assertReplace(
      'this is a bla text',
      RegExp(r'(th)is(?=.*bla)'),
      '\$0',
      'this',
    );
    assertReplace(
      'this is a bla text',
      RegExp(r'(th)is(?=.*bla)'),
      '\$0\$1',
      'thisth',
    );
    assertReplace(
      'this is a bla text',
      RegExp(r'bla(?=\stext$)'),
      'foo',
      'foo',
    );
    assertReplace(
      'this is a bla text',
      RegExp(r'b(la)(?=\stext$)'),
      'f\$1',
      'fla',
    );
    assertReplace(
      'this is a bla text',
      RegExp(r'b(la)(?=\stext$)'),
      'f\$0',
      'fbla',
    );
    assertReplace(
      'this is a bla text',
      RegExp(r'b(la)(?=\stext$)'),
      '\$0ah',
      'blaah',
    );
  });

  test('issue #19740 Find and replace capture group/backreference inserts `undefined` instead of empty string', () {
    assertReplace('abcd', RegExp('a(z)?'), r'a{$1}', 'a{}');
  });

  test('buildReplaceStringWithCasePreserved test', () {
    assertCase(['abc'], 'Def', 'def');
    assertCase(['Abc'], 'Def', 'Def');
    assertCase(['ABC'], 'Def', 'DEF');
    assertCase(['abc', 'Abc'], 'Def', 'def');
    assertCase(['Abc', 'abc'], 'Def', 'Def');
    assertCase(['ABC', 'abc'], 'Def', 'DEF');
    assertCase(['aBc', 'abc'], 'Def', 'def');
    assertCase(['AbC'], 'Def', 'Def');
    assertCase(['aBC'], 'Def', 'def');
    assertCase(['aBc'], 'DeF', 'deF');
    assertCase(['Foo-Bar'], 'newfoo-newbar', 'Newfoo-Newbar');
    assertCase(['Foo-Bar-Abc'], 'newfoo-newbar-newabc', 'Newfoo-Newbar-Newabc');
    assertCase(['Foo-Bar-abc'], 'newfoo-newbar', 'Newfoo-newbar');
    assertCase(['foo-Bar'], 'newfoo-newbar', 'newfoo-Newbar');
    assertCase(['foo-BAR'], 'newfoo-newbar', 'newfoo-NEWBAR');
    assertCase(['foO-BAR'], 'NewFoo-NewBar', 'newFoo-NEWBAR');
    assertCase(['Foo_Bar'], 'newfoo_newbar', 'Newfoo_Newbar');
    assertCase(['Foo_Bar_Abc'], 'newfoo_newbar_newabc', 'Newfoo_Newbar_Newabc');
    assertCase(['Foo_Bar_abc'], 'newfoo_newbar', 'Newfoo_newbar');
    assertCase(['Foo_Bar-abc'], 'newfoo_newbar-abc', 'Newfoo_newbar-abc');
    assertCase(['foo_Bar'], 'newfoo_newbar', 'newfoo_Newbar');
    assertCase(['Foo_BAR'], 'newfoo_newbar', 'Newfoo_NEWBAR');
  });

  test('preserve case', () {
    assertPreserved(['abc'], 'Def', 'def');
    assertPreserved(['Abc'], 'Def', 'Def');
    assertPreserved(['ABC'], 'Def', 'DEF');
    assertPreserved(['abc', 'Abc'], 'Def', 'def');
    assertPreserved(['Abc', 'abc'], 'Def', 'Def');
    assertPreserved(['ABC', 'abc'], 'Def', 'DEF');
    assertPreserved(['aBc', 'abc'], 'Def', 'def');
    assertPreserved(['AbC'], 'Def', 'Def');
    assertPreserved(['aBC'], 'Def', 'def');
    assertPreserved(['aBc'], 'DeF', 'deF');
    assertPreserved(['Foo-Bar'], 'newfoo-newbar', 'Newfoo-Newbar');
    assertPreserved(
      ['Foo-Bar-Abc'],
      'newfoo-newbar-newabc',
      'Newfoo-Newbar-Newabc',
    );
    assertPreserved(['Foo-Bar-abc'], 'newfoo-newbar', 'Newfoo-newbar');
    assertPreserved(['foo-Bar'], 'newfoo-newbar', 'newfoo-Newbar');
    assertPreserved(['foo-BAR'], 'newfoo-newbar', 'newfoo-NEWBAR');
    assertPreserved(['foO-BAR'], 'NewFoo-NewBar', 'newFoo-NEWBAR');
    assertPreserved(['Foo_Bar'], 'newfoo_newbar', 'Newfoo_Newbar');
    assertPreserved(
      ['Foo_Bar_Abc'],
      'newfoo_newbar_newabc',
      'Newfoo_Newbar_Newabc',
    );
    assertPreserved(['Foo_Bar_abc'], 'newfoo_newbar', 'Newfoo_newbar');
    assertPreserved(['Foo_Bar-abc'], 'newfoo_newbar-abc', 'Newfoo_newbar-abc');
    assertPreserved(['foo_Bar'], 'newfoo_newbar', 'newfoo_Newbar');
    assertPreserved(['foo_BAR'], 'newfoo_newbar', 'newfoo_NEWBAR');
  });
}
