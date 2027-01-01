import 'package:donaco/src/editor/contrib/find/browser/replace_pattern.dart';
import 'package:test/test.dart';

/// What a replacement does in another way than in VS Code, and what upstream does not
/// test; `port/notes/cursor.md` says what VS Code does.
void main() {
  String replace(
    String match,
    String replacement, {
    bool preserveCase = false,
  }) =>
      parseReplaceString(replacement)
          .buildReplaceString([match], preserveCase: preserveCase);

  test('a letter with two halves changes its case', () {
    // Deseret.
    expect(replace('𐐀𐐁', r'\L$0'), '𐐨𐐩');
    expect(replace('𐐨𐐩𐐪', r'\u$0'), '𐐀𐐩𐐪');
    expect(replace('𐐨𐐩𐐪', r'\u\u$0'), '𐐀𐐁𐐪');
    expect(replace('𐐀𐐁𐐂', r'\l$0'), '𐐨𐐁𐐂');
    expect(replace('𐐨𐐩𐐪', r'\l\U$0'), '𐐨𐐁𐐂');
    expect(replace('𐐀𐐩', '𐐪𐐫', preserveCase: true), '𐐂𐐫');
    expect(replace('𐐨𐐁', '𐐂𐐃', preserveCase: true), '𐐪𐐃');
  });

  test('a sigma knows the end of its word', () {
    expect(replace('ΟΔΟΣ', r'\L$0'), 'οδος');
    expect(replace('ΟΣ', r'\u\L$0'), 'Ος');
    expect(replace('ΟΔΟΣ', r'\l\l\l\l$0'), 'οδος');
    expect(replace('ΣΟΣ', r'\l$0'), 'σΟΣ');
    // This letter gets longer.
    expect(replace('İΣΑΣ', r'\l\L$0'), 'i\u0307σας');
  });

  test('a dollar before a backslash leaves it its meaning', () {
    expect(replace('', r'$\n'), '\$\n');
    expect(replace('', r'$\\'), r'$\');
    expect(replace('a', r'$\u$0'), r'$A');
  });

  test('operations for more characters than there are', () {
    expect(replace('', r'\u\U$0'), '');
    expect(replace('a', r'\u\l\U$0'), 'A');
    expect(replace('ab', r'\u\l$0'), 'Ab');
  });

  test('operations wait for the next group and count once', () {
    expect(replace('ab', r'\uxy$0$0'), 'xyAbab');
    expect(replace('ab', r'x\U'), 'x');
  });

  test('groups that are not there', () {
    String build(int matchIndex, List<String?>? matches) =>
        ReplacePattern([MatchPiece(matchIndex)]).buildReplaceString(matches);
    expect(build(0, null), '');
    expect(build(1, const ['a']), r'$1');
    expect(build(1, const ['a', null]), '');
    expect(build(12, const ['a']), r'$12');
    expect(build(12, const ['a', 'b']), 'b2');
    expect(build(12, const ['a', null]), '2');
    expect(build(20, const ['a', 'b']), r'$20');
    expect(build(20, const ['a', 'b', 'c']), 'c0');
    expect(build(10, List.filled(11, 'x')), 'x');
  });

  test('knows whether it needs the match', () {
    expect(
      const ReplacePattern.fromStaticValue(r'$1').hasReplacementPatterns,
      false,
    );
    expect(ReplacePattern(const []).hasReplacementPatterns, false);
    expect(parseReplaceString('').hasReplacementPatterns, false);
    expect(parseReplaceString(r'a\n$$').hasReplacementPatterns, false);
    expect(parseReplaceString(r'$0').hasReplacementPatterns, true);
    expect(
      ReplacePattern(const [StaticPiece('a'), StaticPiece('b')])
          .buildReplaceString(null),
      'ab',
    );
  });

  test('keeps the case of the match only if it should', () {
    const pattern = ReplacePattern.fromStaticValue('ab');
    expect(pattern.buildReplaceString(const ['XY']), 'ab');
    expect(pattern.buildReplaceString(const ['XY'], preserveCase: true), 'AB');
  });

  test('is a value', () {
    final pattern = parseReplaceString(r'a\u$1');
    expect(
      pattern,
      ReplacePattern(const [
        StaticPiece('a'),
        MatchPiece(1, [.upper]),
      ]),
    );
    expect(
      pattern.hashCode,
      ReplacePattern(const [
        StaticPiece('a'),
        MatchPiece(1, [.upper]),
      ]).hashCode,
    );
    for (final other in [r'a\l$1', r'a\u$2', r'b\u$1', r'a\u$1b', 'a']) {
      expect(parseReplaceString(other), isNot(pattern), reason: other);
      expect(parseReplaceString(other).hashCode, isNot(pattern.hashCode));
    }
    expect(
      parseReplaceString('a').hashCode,
      isNot(parseReplaceString('b').hashCode),
    );
  });
}
