import 'package:test/test.dart';

import 'find.dart';

// What is expected here is what the wasm of `vscode-oniguruma` does.
void main() {
  test('alternatives', () {
    expectMatches(const [
      ('a|b', 'cb', [(1, 2)]),
      ('a|b', 'ac', [(0, 1)]),
      ('ab|ac', 'ac', [(0, 2)]),
      ('ab|ac', 'ad', null),
      ('ab|a|b', 'ab', [(0, 2)]),
      ('ab|a|b', 'a', [(0, 1)]),
      ('ab|a|b', 'b', [(0, 1)]),
      ('foo|bar|fob', 'fob', [(0, 3)]),
      ('foo|bar|fob', 'bar', [(0, 3)]),
      ('foo|bar|fob', 'fox', null),
      ('abc|ab|a', 'ab', [(0, 2)]),
      ('abc|ab|a', 'abd', [(0, 2)]),
      ('abc|ab|a', 'a', [(0, 1)]),
      ('x|ab|ay|a', 'ay', [(0, 2)]),
      ('x|ab|ay|a', 'az', [(0, 1)]),
      ('x|ab|ay|a', 'x', [(0, 1)]),
      ('(?:ab|a)(?:bc|c)', 'abc', [(0, 3)]),
      ('(?:ab|a)(?:bc|c)', 'abbc', [(0, 4)]),
      ('(?:a|ab|abc)c', 'abcc', [(0, 3)]),
      ('(?:a|ab|abc)c', 'abc', [(0, 3)]),
      ('(?:a|ab|abc)c', 'ac', [(0, 2)]),
      ('a||b', 'b', [(0, 0)]),
      ('a||b', 'a', [(0, 1)]),
      ('(?:a|)b', 'ab', [(0, 2)]),
      ('(?:a|)b', 'b', [(0, 1)]),
      ('|a', 'a', [(0, 0)]),
      ('(?:é|日|a)+', 'a日éb', [(0, 3)]),
      ('(?:a|^)b', 'b', [(0, 1)]),
      ('(?:a|^)b', 'cab', [(1, 3)]),
      ('(?:a|^)b', 'cb', null),
      (r'(?:^|$|x)y?', 'axy', [(0, 0)]),
      (r'(?:a|b|$)', 'c', [(1, 1)]),
      (r'(?:abc|abd|x|)$', 'abd', [(0, 3)]),
      (r'(?:abc|abd|x|)$', 'ab', [(2, 2)]),
      ('(?i)(?:ab|ß|k)x', 'SSx', [(0, 3)]),
      ('(?i)(?:ab|ß|k)x', '\u212aX', [(0, 2)]),
      ('(?i)(?:ab|ß|k)x', 'ABx', [(0, 3)]),
    ]);
  });

  test('repeats of what is longer than a character', () {
    expectMatches(const [
      ('(?:ab)*', 'ababa', [(0, 4)]),
      ('(?:ab)*', 'b', [(0, 0)]),
      ('(?:ab)+c', 'ababc', [(0, 5)]),
      ('(?:ab)+c', 'c', null),
      ('(?:ab|a)*b', 'abab', [(0, 4)]),
      ('(?:ab|a)*b', 'aab', [(0, 3)]),
      ('(?:ab|a)*?b', 'aab', [(0, 3)]),
      ('(?:ab){0,2}c', 'abababc', [(2, 7)]),
      ('(?:ab){0,2}?c', 'ababc', [(0, 5)]),
      ('(?:ab){2,}', 'ababab', [(0, 6)]),
      ('(?:ab){2,}', 'ab', null),
      ('(?:ab){2,}?', 'ababab', [(0, 4)]),
      ('(?:a|bc){3}', 'abca', [(0, 4)]),
      ('(?:a|bc){3}', 'abc', null),
      ('(?:ab?){1,40}c', 'ababaac', [(0, 7)]),
      (
        '(?:abc){30,40}',
        'abcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabc',
        [(0, 120)],
      ),
      (
        '(?:abc){30,40}',
        'abcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabc',
        null,
      ),
      (
        '(?:abc){30,40}?',
        'abcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabc',
        [(0, 90)],
      ),
      (
        '(?:abc){30,}?d',
        'abcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcabcd',
        [(0, 100)],
      ),
      ('(?:a?b?){25,}c', 'abc', [(0, 3)]),
      ('(?:ab?){3}?b', 'abab', [(1, 2)]),
      ('(?:ab?){3}?b', 'aaab', [(0, 4)]),
      ('(?:(?:a|b)c){2,3}', 'acbcacbc', [(0, 6)]),
      ('(?:ab)?+a', 'aba', [(0, 3)]),
      ('(?:ab)?+a', 'a', [(0, 1)]),
      ('(?:a|ab)++c', 'abc', null),
      ('(?:a|ab)++c', 'aac', [(0, 3)]),
      ('(?:){3,}a', 'a', [(0, 1)]),
      ('(?:){0}a', 'a', [(0, 1)]),
    ]);
  });

  test('loops that match nothing', () {
    expectMatches(const [
      ('(?:a?|b)*c', 'aabc', [(0, 4)]),
      ('(?:|a)+b', 'aab', [(0, 3)]),
      ('(?:(a)|b?)*c', 'abc', [(0, 3), (0, 1)]),
      (r'(?:(a|b)|\1?)*c', 'abbc', [(0, 4), (2, 3)]),
      (r'(?:(a?)|b)*\1c', 'abc', [(0, 3), (2, 2)]),
      (r'(?:$b?|a)+', 'aa', [(0, 2)]),
      ('(?:(?=a)b?|a)*b', 'aab', [(0, 3)]),
      ('(?:(?:a|b?)*c?)*d', 'abccad', [(0, 6)]),
      (r'(?:(a?)(b?))*\1\2c', 'abbc', [(0, 4), (3, 3), (3, 3)]),
      ('(?:a*b*){2}c', 'aabbabc', [(0, 7)]),
      (r'(?:\bb?|a)+', 'aa', [(0, 0)]),
      (r'(?:(x)?y?)*\1', 'xyyx', [(0, 4), (0, 1)]),
    ]);
  });

  // Not what the wasm does: it copies a short body, and the first copy may match
  // nothing. With a long body it does the same as here.
  test('a short body that can match nothing makes a loop too', () {
    for (final more in ['', '|q|w|e|r|t|y']) {
      expect(find('(?:^a*$more){2,}', 'aa'), [(0, 0)]);
      expect(find('(?:^a*$more){2,}\$', 'aa'), isNull);
      expect(find('(?:(?:(a|)|b?)$more)+?\$', 'b'), [(0, 1), null]);
    }
  });

  test('a reference in the body of a loop, first in it or not', () {
    const matches = [(0, 2), (0, 1)];
    expectMatches([
      (r'(?:(x|\G)|b\1){2,}?a', 'xa', matches),
      (r'(?:\1b|(x|\G)){2,}?a', 'xa', null),
      (r'(?:(?:c|\1b)|(x|\G)){2,}?a', 'xa', matches),
      (r'(?:(?:\1b|c)|(x|\G)){2,}?a', 'xa', null),
      (r'(?:(x|\G)|b(?(1)c)){2,}?a', 'xa', matches),
      (r'(?:(?~|\1b)(x|\G)){2,}?a', 'xa', matches),
      (r'(?:(?~|e|(?:\1b)?)(x|\G)){2,}?a', 'xa', matches),
      (r'(?:(?=(?~\1b))(x|\G)){2,}?a', 'xa', matches),
      (r'(?:(?=(?~b))(x|\G)){2,}?a', 'xa', null),
      (r'\1c|(?:(x|\G)){2,}a', 'xa', matches),
      (r'c|(?:(x|\G)){2,}a', 'xa', null),
      // In the group itself.
      (r'(?:(x|\G|b\1)){2,}?a', 'xa', matches),
      (r'(?:(\1b|x|\G)){2,}?a', 'xa', null),
      (r'(?:(x|\G|b(?(1)c))){2,}?a', 'xa', matches),
      (r'(?:((?(1)c|d)|x|\G)){2,}?a', 'xa', null),
    ]);
  });
  test('a group that has to match, and nothing else', () {
    expectMatches([
      (r'(a)?(?(1))c', 'c', null),
      (r'(a)?(?(1))c', 'ac', [(0, 2), (0, 1)]),
    ]);
  });
  test('a look ahead that a look behind calls', () {
    expectMatches([
      // A look behind of several lengths ends where it stands, also for a group
      // that it calls.
      (r'((?!b)){0}(?<=xa*\g<1>)b', 'xab', [(2, 3), (2, 2)]),
      (r'((?!b)|cc){0}(?<=\g<1>)b', 'xab', [(2, 3), (2, 2)]),
      (r'((?!b)){0}(?<=aa?\g<1>)b', 'ab', [(1, 2), (1, 1)]),
      (r'((?=b)){0}(?<=aa?\g<1>)b', 'ab', null),
      // One of one length sees all of the text.
      (r'((?!b)){0}(?<=a\g<1>)b', 'ab', null),
      (r'((?=b)){0}(?<=a\g<1>)b', 'ab', [(1, 2), (1, 1)]),
      (r'((?!b)){0}(?<=(?:a|)\g<1>)b', 'ab', [(1, 2), (1, 1)]),
      (r'((?!b)){0}(?<=\g<1>a?)b', 'ab', [(1, 2), (1, 1)]),
    ]);
  });

  test('atomic groups', () {
    expectMatches(const [
      ('(?>a*)a', 'aa', null),
      ('(?>a|b)c', 'bc', [(0, 2)]),
      ('(?>ab|a)b', 'ab', null),
      ('(?>ab|a)b', 'aab', null),
      ('(?>(a)|(b))+c', 'abc', [(0, 3), (0, 1), (1, 2)]),
      ('x(?>(a)|b)*?c', 'xabc', [(0, 4), (1, 2)]),
      ('(?>(a*)b|a)a', 'aaa', [(0, 2), null]),
      ('(?>a*?)b', 'aab', [(2, 3)]),
      ('(?>(?:ab)+)a', 'ababa', [(0, 5)]),
      ('(?>(?:ab)+)a', 'abab', null),
      ('(?:(?>(a)b?)c|abd)', 'abd', [(0, 3), null]),
      (r'(?>\Ka)b', 'ab', [(0, 2)]),
      ('(?>(?>a+)b|a)c', 'aac', [(1, 3)]),
      ('(?>(?>a+)b|a)c', 'aabc', [(0, 4)]),
      ('(?>a{2,3})a', 'aaa', null),
      ('(?>a{2,3})a', 'aaaa', [(0, 4)]),
    ]);
  });

  test('looks ahead', () {
    expectMatches(const [
      ('(?=ab)a', 'aab', [(1, 2)]),
      ('(?!ab)a', 'abac', [(2, 3)]),
      ('(?=(a+))a', 'aab', [(0, 1), (0, 2)]),
      ('(?=(a+))b', 'ab', null),
      ('(?=a|b)c', 'c', null),
      (r'(?=a|bc|$)', 'xbc', [(1, 1)]),
      (r'(?=a|bc|$)', 'xy', [(2, 2)]),
      (r'(?!a|bc|$).', 'abcbx', [(2, 3)]),
      (r'(?!a|$)', 'aab', [(2, 2)]),
      ('a(?=[bc])', 'aab', [(1, 2)]),
      ('a(?=[bc])', 'aé', null),
      ('a(?![bc])', 'abacad', [(4, 5)]),
      ('(?=a.*c)ab', 'abab', null),
      ('(?=a.*c)ab', 'ababc', [(0, 2)]),
      ('(?!a.*c)ab', 'ababc', null),
      ('(?!a.*c)ab', 'abab', [(0, 2)]),
      (r'(?=(\w+)\s)\1', 'ab c', [(0, 2), (0, 2)]),
      ('(?!(a)b)a(?(1)x|c)', 'ac', [(0, 2), null]),
      ('(?=a(?!b))a', 'abac', [(2, 3)]),
      ('(?=)a', 'a', [(0, 1)]),
      ('(?!)a', 'a', null),
      ('(?:a|(?=b)c?)+b', 'ab', [(0, 2)]),
      ('(?=日)', 'a日', [(1, 1)]),
      ('(?=😀)', 'a😀', [(1, 1)]),
      ('(?!😀)', '😀', [(2, 2)]),
      ('(?i)(?=ss)', 'aß', [(1, 1)]),
      ('(?i)(?!ss).', 'ßa', [(1, 2)]),
      (r'(?=a$)a', 'a\nb', [(0, 1)]),
      (r'(?=a$)a', 'ab', null),
      ('(?=ab|cd)', 'acd', [(1, 1)]),
      ('(?!ab|cd)[ac]', 'abcdcb', [(4, 5)]),
      (r'(?=a\K)', 'a', [(0, 0)]),
    ]);
  });

  test('looks behind', () {
    expectMatches(const [
      ('(?<=ab)c', 'abc', [(2, 3)]),
      ('(?<=ab)c', 'ac', null),
      ('(?<=ab)c', 'c', null),
      ('(?<!ab)c', 'abc', null),
      ('(?<!ab)c', 'ac', [(1, 2)]),
      ('(?<!ab)c', 'c', [(0, 1)]),
      ('(?<=a|bc)d', 'ad', [(1, 2)]),
      ('(?<=a|bc)d', 'bcd', [(2, 3)]),
      ('(?<=a|bc)d', 'cd', null),
      ('(?<!a|bc)d', 'ad', null),
      ('(?<!a|bc)d', 'bcd', null),
      ('(?<!a|bc)d', 'cd', [(1, 2)]),
      ('(?<=^|a)b', 'b', [(0, 1)]),
      ('(?<=^|a)b', 'cb', null),
      ('(?<=^|a)b', 'ab', [(1, 2)]),
      ('(?<=^|a)b', '\nb', [(1, 2)]),
      ('(?<!^|a)b', 'b', null),
      ('(?<!^|a)b', 'cb', [(1, 2)]),
      ('(?<!^|a)b', 'ab', null),
      ('(?<!^|a)b', '\nb', null),
      ('(?<=^)a', 'a', [(0, 1)]),
      ('(?<=^)a', 'ba', null),
      ('(?<=^)a', 'b\na', [(2, 3)]),
      ('(?<=^).?', 'b\n', [(0, 1)]),
      ('(?<=a.)c', 'abc', [(2, 3)]),
      ('(?<=a.)c', 'abcac', [(2, 3)]),
      ('(?<=a.)c', 'ac', null),
      ('(?<=a.?)c', 'abc', [(2, 3)]),
      ('(?<=a.?)c', 'ac', [(1, 2)]),
      ('(?<=a.?)c', 'c', null),
      ('(?<=a.?)c', 'bbc', null),
      ('(?<!a.?)c', 'abc', null),
      ('(?<!a.?)c', 'ac', null),
      ('(?<!a.?)c', 'c', [(0, 1)]),
      ('(?<!a.?)c', 'bbc', [(2, 3)]),
      ('(?<=a+)b', 'aab', [(2, 3)]),
      ('(?<=a+)b', 'b', null),
      ('(?<=a.*)b', 'axxb', [(3, 4)]),
      ('(?<=a.*)b', 'xxb', null),
      ('(?<!a.*)b', 'axxb', null),
      ('(?<!a.*)b', 'xxb', [(2, 3)]),
      ('(?<=a{2,3})b', 'ab', null),
      ('(?<=a{2,3})b', 'aab', [(2, 3)]),
      ('(?<=a{2,3})b', 'aaaab', [(4, 5)]),
      ('(?<!a{2,3})b', 'ab', [(1, 2)]),
      ('(?<!a{2,3})b', 'aab', null),
      ('(?<=😀)a', '😀a', [(2, 3)]),
      ('(?<=😀)a', 'a', null),
      ('(?<=😀.)a', '😀ba', [(3, 4)]),
      ('(?<=😀.)a', '😀😀a', [(4, 5)]),
      ('(?<=[^a])b', 'éb', [(1, 2)]),
      ('(?<=[^a])b', 'ab', null),
      ('(?<=[^a])b', 'b', null),
      ('(?<=日)a', '日a', [(1, 2)]),
      ('(?<=(a|b))c', 'bc', [(1, 2), (0, 1)]),
      ('(?<=(a)|b)c', 'ac', [(1, 2), (0, 1)]),
      ('(?<=(a)|b)c', 'bc', [(1, 2), null]),
      (r'(?<=(a|bc))\1', 'bcbc', [(2, 4), (0, 2)]),
      (r'(?<=(a|bc))\1', 'aa', [(1, 2), (0, 1)]),
      ('(?<=a(b|cd)e)f', 'acdef', [(4, 5), (1, 3)]),
      ('(?<=a(b|cd)e)f', 'abef', [(3, 4), (1, 2)]),
      ('(?<=a(b|cd)e)f', 'aef', null),
      ('(?i)(?<=AB)c', 'abC', [(2, 3)]),
      ('(?i)(?<=AB)c', 'aC', null),
      ('(?i)(?<=\u212a)c', 'kc', [(1, 2)]),
      ('(?i)(?<=ß)c', 'ßc', [(1, 2)]),
      ('(?i)(?<=ß)c', 'ẞc', [(1, 2)]),
      ('(?<=(?>a|ab))c', 'abc', null),
      ('(?<=(?>a|ab))c', 'ac', [(1, 2)]),
      (r'(?<=\Ga)b', 'ab', [(1, 2)]),
      (r'(?<=a$)', 'a\nb', [(1, 1)]),
      (r'(?<=a$)', 'ab', null),
      (r'(?<=\sa)b', ' ab', [(2, 3)]),
      (r'(?<=\sa)b', 'xab', null),
      ('(?<=(?<=a)b)c', 'abc', [(2, 3)]),
      ('(?<=(?<=a)b)c', 'xbc', null),
      ('(?<!(?<!a)b)c', 'abc', [(2, 3)]),
      ('(?<!(?<!a)b)c', 'xbc', null),
      ('(?<=a|^b|cd)x', 'bx', [(1, 2)]),
      ('(?<=a|^b|cd)x', 'abx', null),
      ('(?<=a|^b|cd)x', 'cdx', [(2, 3)]),
      ('(?<=a|^b|cd)x', 'ax', [(1, 2)]),
      ('(?<=ab|cb)x', 'abx', [(2, 3)]),
      ('(?<=ab|cb)x', 'cbx', [(2, 3)]),
      ('(?<=ab|cb)x', 'bx', null),
      ('(?<=ab|cb)x', 'db', null),
      ('(?<!ab|cb)x', 'abx', null),
      ('(?<!ab|cb)x', 'cbx', null),
      ('(?<!ab|cb)x', 'bx', [(1, 2)]),
      ('(?<=ab?|c)x', 'abx', [(2, 3)]),
      ('(?<=ab?|c)x', 'cx', [(1, 2)]),
      ('(?<=ab?|c)x', 'ax', [(1, 2)]),
      ('(?<=ab?|c)x', 'bx', null),
      ('(?<=a)(?<=.)b', 'ab', [(1, 2)]),
      ('(?<=(?:ab)+)c', 'ababc', [(4, 5)]),
      ('(?<=(?:ab)+)c', 'bc', null),
      (r'(?<=[ab]\w)c', 'adc', [(2, 3)]),
      (r'(?<=[ab]\w)c', 'dc', null),
      ('(?<=a|ab|b)c', 'abc', [(2, 3)]),
      ('(?<=ab)(?:c|(?<=b)d)', 'abd', [(2, 3)]),
      ('(?<=^a|b)c', 'ac', [(1, 2)]),
      ('(?<=^a|b)c', 'xac', null),
      ('(?<=^a|b)c', 'bc', [(1, 2)]),
    ]);
    expect(find(r'(?<=\Ga)b', 'ab', start: 1), null, reason: r'(?<=\Ga)b');
  });

  test('conditions', () {
    expectMatches(const [
      ('(?((?=a))ab|c)', 'ab', [(0, 2)]),
      ('(?((?=a))ab|c)', 'c', [(0, 1)]),
      ('(?((?=a))ab|c)', 'ac', [(1, 2)]),
      ('(?((?!a))b|ac)', 'ac', [(0, 2)]),
      ('(?((?!a))b|ac)', 'b', [(0, 1)]),
      ('(?(a+)b|c)', 'aab', [(0, 3)]),
      ('(?(a+)b|c)', 'c', [(0, 1)]),
      ('(?(a|b)c|d)', 'bc', [(0, 2)]),
      ('(?(a|b)c|d)', 'd', [(0, 1)]),
      ('(?(a?)b|c)', 'ab', [(0, 2)]),
      ('(?(a?)b|c)', 'b', [(0, 1)]),
      ('(?(a?)b|c)', 'c', null),
      (r'(a)?(?(1)b)\w', 'abc', [(0, 3), (0, 1)]),
      (r'(a)?(?(1)b)\w', 'c', [(0, 1), null]),
      (r'(a)?(?(1)b)\w', 'bc', [(0, 1), null]),
      ('(?(^)a|b)', 'ab', [(0, 1)]),
      ('(?(^)a|b)', 'b', null),
      (r'(?((a))\1|b)', 'aa', [(0, 2), (0, 1)]),
      (r'(?((a))\1|b)', 'b', [(0, 1), null]),
      ('(?:(a)|b)(?(1)c|d)', 'ac', [(0, 2), (0, 1)]),
      ('(?:(a)|b)(?(1)c|d)', 'bd', [(0, 2), null]),
      ('(?:(a)|b)(?(1)c|d)', 'ad', null),
      ('(?(a)b|ac)', 'ac', null),
    ]);
  });

  test('assertions together', () {
    expectMatches(const [
      (r'(?:^|$)', 'a', [(0, 0)]),
      (r'(?:^a|b$)', 'cb', [(1, 2)]),
      (r'(?:^a|b$)', 'ab', [(0, 1)]),
      (r'(?:\b|_)a', '_a', [(0, 2)]),
      (r'(?:\b|_)a', 'ba a', [(3, 4)]),
      (r'(?:\B|x)a', 'a ba', [(3, 4)]),
      (r'(?:^|\s|$)a', 'ba a', [(2, 4)]),
      (r'\b\B', 'a', null),
      (r'\Ba\b', 'ba', [(1, 2)]),
      (r'\Ba\b', 'a', null),
      (r'\bé', 'aé é', [(3, 4)]),
      (r'é\b', 'éa é', [(3, 4)]),
      (r'(?:\A|\G|x)a', 'ba xa', [(3, 5)]),
      (r'(?:\z|\Z|x)', 'ab\n', [(2, 2)]),
      (r'(?=\b)a', 'ba a', [(3, 4)]),
      (r'(?!\b)a', 'a ba', [(3, 4)]),
      (r'(?W)(?:\b|x)a', 'éa', [(1, 2)]),
      ('(?=^|b)', 'ab', [(0, 0)]),
    ]);
    expect(find(r'(?:\A|\G|x)a', 'baa', start: 1), [
      (1, 2),
    ], reason: r'(?:\A|\G|x)a');
  });

  test('absent functions', () {
    expectMatches(const [
      ('(?~a)', 'bba', [(0, 2)]),
      ('(?~a)', 'a', [(0, 0)]),
      ('(?~a)', '', [(0, 0)]),
      ('(?~ab)b', 'ab', [(1, 2)]),
      ('(?~ab)b', 'xab', [(2, 3)]),
      (r'/\*(?~\*/)\*/', '/* a */ b */', [(0, 7)]),
      ('(?~a|bc)', 'dbbc', [(0, 2)]),
      ('(?~a|bc)', 'xa', [(0, 1)]),
      ('(?~)', 'a', [(0, 0)]),
      ('(?~a+)b', 'bab', [(0, 1)]),
      ('(?~|a)b*', 'bba', [(0, 2)]),
      ('(?~|a).*(?~|)a', 'bba', [(0, 3)]),
      ('(?~|a|.*)a', 'bba', [(0, 3)]),
      ('(?~|a|b*?)a', 'bba', [(0, 3)]),
      (r'(?~|日)\O*', 'a😀日', [(0, 3)]),
      (r'(?~|(a)b)\O*', 'cab', [(0, 1), null]),
      ('(?:(?~|b)a|ab)', 'ab', [(0, 1)]),
      ('(?:(?~b)x|ab)', 'ab', [(0, 2)]),
      ('((?~|a)b)?a', 'ba', [(1, 2), null]),
    ]);
  });

  test('calls', () {
    expectMatches(const [
      (r'(a|b\g<1>c)', 'bbacc', [(0, 5), (0, 5)]),
      (r'(a|b\g<1>c)', 'bba', [(2, 3), (2, 3)]),
      (r'(?<p>\((?:[^()]|\g<p>)*\))', 'a(b(c)(d))e', [(1, 10), (1, 10)]),
      (r'(?<p>\((?:[^()]|\g<p>)*\))', '((a)', [(1, 4), (1, 4)]),
      (r'\A(?<a>|.|(?:(?<b>.)\g<a>\k<b>))\z', 'aba', [(0, 3), (0, 3), (0, 1)]),
      (r'(\w)\g<1>\1', 'aba', null),
      (r'(\w)\g<1>\1', 'abb', [(0, 3), (1, 2)]),
      (r'(?:(a)\g<1>?)+', 'aaa', [(0, 3), (2, 3)]),
      (r'(a(b)?)\g<1>', 'aba', [(0, 3), (2, 3), (1, 2)]),
      (r'(a(b)?)\g<1>', 'aab', [(0, 3), (1, 3), (2, 3)]),
      (r'(a(b)?)\g<1>\2', 'abab', [(0, 4), (2, 3), (1, 2)]),
      (r'(?i:(a))\g<1>', 'AA', [(0, 2), (1, 2)]),
      (r'(a){0}\g<1>b', 'ab', [(0, 2), (0, 1)]),
      (r'(?<x>a\g<y>?)(?<y>b\g<x>?)', 'abab', [(0, 4), (0, 3), (3, 4)]),
      (r'(a\g<1>?b)', 'aabb', [(0, 4), (0, 4)]),
      (r'(a\g<1>?b)', 'aab', [(1, 3), (1, 3)]),
      (r'(a\g<1>?)b', 'aaaaaaaaaaaaaaaaaaab', [(0, 20), (0, 19)]),
      (r'(a\g<1>?)b', 'aaaaaaaaaaaaaaaaaaaaab', [(1, 22), (1, 21)]),
      (r'(a\g<1>?)b', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaab', [(10, 31), (10, 30)]),
      (r'(?:\g<1>|x)(a){0}y', 'ay', [(0, 2), (0, 1)]),
      (r'(?:\g<1>|x)(a){0}y', 'xy', [(0, 2), null]),
      (r'(a+)\g<1>b', 'aaab', [(0, 4), (2, 3)]),
      (r'(?>(a|ab)\g<1>)c', 'abac', [(0, 4), (2, 3)]),
      (r'(?>(a|ab)\g<1>)c', 'aabc', null),
      (r'(\((?:a|\g<1>){2}\))', '((aa)a)', [(0, 7), (0, 7)]),
      (r'(\((?:a|\g<1>){2}\))', '((aa)(aa))', [(0, 10), (0, 10)]),
      (r'((a)|b\g<1>)\2', 'aa', [(0, 2), (0, 1), (0, 1)]),
      (r'((a)|b\g<1>)\2', 'baa', [(0, 3), (0, 2), (1, 2)]),
      (r'(?<n>[a-z]|\((?:\g<n>,){2}\))x', '((a,b,),c,)x', [(0, 12), (0, 11)]),
      (r'(?=(a))\g<1>', 'a', [(0, 1), (0, 1)]),
      (r'(?<=(a))\g<1>', 'aa', [(1, 2), (1, 2)]),
      (r'(a?)\g<1>*b', 'aab', [(0, 3), (2, 2)]),
    ]);
  });

  test('what an absent function hides', () {
    expectMatches(const [
      ('(?~|x)ab(?:(?!x)|q)', 'abx', [(0, 2)]),
      (r'(?~|\n)[ab]+(?!\n|c)', 'ab\n', [(0, 2)]),
      (r'(?~|\n)[ab]+(?!\n|c)', 'ab', [(0, 2)]),
      (r'(?~|a)\B', 'a', [(0, 0)]),
      (r'(?~|a)\b', 'a', [(1, 1)]),
      ('(?~|a|(?!a)b?)', 'ba', [(0, 1)]),
      (r'x(?~|a)\b', 'xa', null),
    ]);
  });

  test('halves of characters', () {
    expectMatches(const [
      (r'\x{d83d}', '😀', null),
      (r'[\x{d83d}]', '😀', null),
      (r'a\x{d83d}', 'a😀', null),
      (r'\x{d83d}\x{de00}', '😀', null),
    ]);
  });

  test('a match that begins elsewhere', () {
    expectMatches(const [
      (r'a\Kb|c', 'ab', [(1, 2)]),
      (r'a\Kb|c', 'c', [(0, 1)]),
      (r'(?:a\K)*b', 'aab', [(2, 3)]),
      (r'(?:a\Kc|ab)', 'ab', [(0, 2)]),
      (r'(?=ab\K)a', 'ab', [(1, 1)]),
      (r'a\K', 'a', [(1, 1)]),
      (r'(a\Kb)', 'ab', [(1, 2), (0, 2)]),
    ]);
  });

  test('repeats within each other do not make a large program', () {
    String nested(String repeat, {int depth = 100}) =>
        '${'(?:' * depth}ab${')${repeat}c' * depth}';
    for (final repeat in [
      '+',
      '*',
      '?',
      '{2}',
      '{1,2}',
      '{2,}',
      '+?',
      '{3}?',
    ]) {
      final size = programOf(nested(repeat)).code.length;
      expect(size, lessThan(2500), reason: repeat);
    }
    final stacked = programOf('a${'{1,2}' * 250}');
    expect(stacked.code.length, lessThan(12000));
  });

  test('calls within each other do not make a large program', () {
    final groups = [
      for (var i = 0; i < 12; i++) '(?<g$i>(?:\\g<g${i + 1}>){5})',
      '(?<g12>x)',
    ];
    final program = programOf('${groups.join('|')}|(?:\\g<g0>){29}');
    expect(program.code.length, lessThan(1500));
  });

  test('many alternatives', () {
    final words = [for (var i = 0; i < 20000; i++) 'w$i'];
    expect(match(words.join('|'), 'w19999'), 'w1');
    expect(match('(?:${words.reversed.join('|')});', 'w19999;'), 'w19999;');
  });
}
